package main

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"sort"
	"strings"
	"time"

	bolt "go.etcd.io/bbolt"
)

// 账号、设备、登录会话、审计与小时级统计都落在独立的 bbolt 文件里，
// 与服务器上其它站点不共享任何数据。
var (
	bucketUsers     = []byte("users")
	bucketUsernames = []byte("usernames")
	bucketDevices   = []byte("devices")
	bucketSessions  = []byte("sessions")
	bucketStats     = []byte("stats")
)

var errNotFound = errors.New("not found")

type User struct {
	ID           string `json:"id"`
	Username     string `json:"username"`
	Nickname     string `json:"nickname"`
	PasswordHash string `json:"passwordHash"`
	CreatedAt    int64  `json:"createdAt"`
	Disabled     bool   `json:"disabled"`
	LastLoginAt  int64  `json:"lastLoginAt"`
	LastLoginIP  string `json:"lastLoginIp"`
	LoginCount   int64  `json:"loginCount"`
}

type Device struct {
	ID        string `json:"id"`
	UserID    string `json:"userId"`
	Model     string `json:"model"`
	Platform  string `json:"platform"`
	Name      string `json:"name"`
	CreatedAt int64  `json:"createdAt"`
	LastSeen  int64  `json:"lastSeen"`
}

type Session struct {
	TokenHash  string `json:"tokenHash"`
	UserID     string `json:"userId"`
	DeviceID   string `json:"deviceId"`
	CreatedAt  int64  `json:"createdAt"`
	LastSeenAt int64  `json:"lastSeenAt"`
	ExpiresAt  int64  `json:"expiresAt"`
	IP         string `json:"ip"`
	UA         string `json:"ua"`
}

type Store struct {
	db         *bolt.DB
	auditCount int
}

func OpenStore(path string) (*Store, error) {
	db, err := bolt.Open(path, 0o600, &bolt.Options{Timeout: 5 * time.Second})
	if err != nil {
		return nil, err
	}
	s := &Store{db: db}
	err = db.Update(func(tx *bolt.Tx) error {
		for _, name := range [][]byte{bucketUsers, bucketUsernames, bucketDevices, bucketSessions, bucketAudit, bucketStats} {
			if _, err := tx.CreateBucketIfNotExists(name); err != nil {
				return err
			}
		}
		_ = tx.Bucket(bucketAudit).ForEach(func(_, _ []byte) error {
			s.auditCount++
			return nil
		})
		return nil
	})
	if err != nil {
		_ = db.Close()
		return nil, err
	}
	return s, nil
}

func (s *Store) Close() error { return s.db.Close() }

// Ping 确认数据库可读，用于就绪探针。
func (s *Store) Ping() error {
	return s.db.View(func(tx *bolt.Tx) error {
		if tx.Bucket(bucketUsers) == nil {
			return errors.New("数据文件结构不完整")
		}
		return nil
	})
}

func randomHex(n int) string {
	buf := make([]byte, n)
	if _, err := rand.Read(buf); err != nil {
		panic(err)
	}
	return hex.EncodeToString(buf)
}

func newID(prefix string) string {
	return prefix + "_" + randomHex(9)
}

// ---------- 密码 ----------

const pbkdf2Iterations = 210000

func pbkdf2Key(password, salt []byte, iter, keyLen int) []byte {
	hLen := sha256.Size
	blocks := (keyLen + hLen - 1) / hLen
	out := make([]byte, 0, blocks*hLen)
	for block := 1; block <= blocks; block++ {
		mac := hmac.New(sha256.New, password)
		mac.Write(salt)
		var idx [4]byte
		binary.BigEndian.PutUint32(idx[:], uint32(block))
		mac.Write(idx[:])
		u := mac.Sum(nil)
		t := make([]byte, len(u))
		copy(t, u)
		for i := 1; i < iter; i++ {
			mac = hmac.New(sha256.New, password)
			mac.Write(u)
			u = mac.Sum(nil)
			for j := range t {
				t[j] ^= u[j]
			}
		}
		out = append(out, t...)
	}
	return out[:keyLen]
}

func hashPassword(password string) string {
	salt := make([]byte, 16)
	if _, err := rand.Read(salt); err != nil {
		panic(err)
	}
	key := pbkdf2Key([]byte(password), salt, pbkdf2Iterations, 32)
	return fmt.Sprintf("pbkdf2$%d$%s$%s", pbkdf2Iterations,
		base64.RawStdEncoding.EncodeToString(salt),
		base64.RawStdEncoding.EncodeToString(key))
}

func verifyPassword(encoded, password string) bool {
	parts := strings.Split(encoded, "$")
	if len(parts) != 4 || parts[0] != "pbkdf2" {
		return false
	}
	var iter int
	if _, err := fmt.Sscanf(parts[1], "%d", &iter); err != nil || iter <= 0 {
		return false
	}
	salt, err := base64.RawStdEncoding.DecodeString(parts[2])
	if err != nil {
		return false
	}
	want, err := base64.RawStdEncoding.DecodeString(parts[3])
	if err != nil {
		return false
	}
	got := pbkdf2Key([]byte(password), salt, iter, len(want))
	return subtle.ConstantTimeCompare(got, want) == 1
}

func hashToken(token string) string {
	sum := sha256.Sum256([]byte(token))
	return hex.EncodeToString(sum[:])
}

// ---------- 用户 ----------

func normalizeUsername(name string) string {
	return strings.ToLower(strings.TrimSpace(name))
}

func validateUsername(name string) error {
	if len(name) < 3 || len(name) > 24 {
		return errors.New("用户名长度需为 3-24 个字符")
	}
	for _, r := range name {
		ok := (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z') ||
			(r >= '0' && r <= '9') || r == '_' || r == '-'
		if !ok {
			return errors.New("用户名只能包含字母、数字、下划线和短横线")
		}
	}
	return nil
}

func validatePassword(password string) error {
	if len(password) < 8 || len(password) > 72 {
		return errors.New("密码长度需为 8-72 个字符")
	}
	return nil
}

func (s *Store) CreateUser(username, password, nickname string) (*User, error) {
	if err := validateUsername(username); err != nil {
		return nil, err
	}
	if err := validatePassword(password); err != nil {
		return nil, err
	}
	username = strings.TrimSpace(username)
	key := normalizeUsername(username)
	nickname = strings.TrimSpace(nickname)
	if nickname == "" {
		nickname = username
	}
	if len([]rune(nickname)) > 24 {
		return nil, errors.New("昵称不能超过 24 个字符")
	}
	user := &User{
		ID:           newID("u"),
		Username:     username,
		Nickname:     nickname,
		PasswordHash: hashPassword(password),
		CreatedAt:    time.Now().Unix(),
	}
	err := s.db.Update(func(tx *bolt.Tx) error {
		if tx.Bucket(bucketUsernames).Get([]byte(key)) != nil {
			return errors.New("用户名已被占用")
		}
		raw, _ := json.Marshal(user)
		if err := tx.Bucket(bucketUsers).Put([]byte(user.ID), raw); err != nil {
			return err
		}
		return tx.Bucket(bucketUsernames).Put([]byte(key), []byte(user.ID))
	})
	if err != nil {
		return nil, err
	}
	return user, nil
}

func (s *Store) GetUserByUsername(username string) (*User, error) {
	var user *User
	err := s.db.View(func(tx *bolt.Tx) error {
		id := tx.Bucket(bucketUsernames).Get([]byte(normalizeUsername(username)))
		if id == nil {
			return errNotFound
		}
		raw := tx.Bucket(bucketUsers).Get(id)
		if raw == nil {
			return errNotFound
		}
		u := new(User)
		if err := json.Unmarshal(raw, u); err != nil {
			return err
		}
		user = u
		return nil
	})
	return user, err
}

func (s *Store) GetUserByID(id string) (*User, error) {
	var user *User
	err := s.db.View(func(tx *bolt.Tx) error {
		raw := tx.Bucket(bucketUsers).Get([]byte(id))
		if raw == nil {
			return errNotFound
		}
		u := new(User)
		if err := json.Unmarshal(raw, u); err != nil {
			return err
		}
		user = u
		return nil
	})
	return user, err
}

func (s *Store) UpdatePassword(userID, oldPassword, newPassword string) error {
	if err := validatePassword(newPassword); err != nil {
		return err
	}
	return s.db.Update(func(tx *bolt.Tx) error {
		b := tx.Bucket(bucketUsers)
		raw := b.Get([]byte(userID))
		if raw == nil {
			return errNotFound
		}
		u := new(User)
		if err := json.Unmarshal(raw, u); err != nil {
			return err
		}
		if !verifyPassword(u.PasswordHash, oldPassword) {
			return errors.New("原密码不正确")
		}
		u.PasswordHash = hashPassword(newPassword)
		updated, _ := json.Marshal(u)
		return b.Put([]byte(userID), updated)
	})
}

// ResetUserPassword 供后台直接重置密码（不需要原密码）。
func (s *Store) ResetUserPassword(userID, newPassword string) error {
	if err := validatePassword(newPassword); err != nil {
		return err
	}
	return s.db.Update(func(tx *bolt.Tx) error {
		b := tx.Bucket(bucketUsers)
		raw := b.Get([]byte(userID))
		if raw == nil {
			return errNotFound
		}
		u := new(User)
		if err := json.Unmarshal(raw, u); err != nil {
			return err
		}
		u.PasswordHash = hashPassword(newPassword)
		updated, _ := json.Marshal(u)
		return b.Put([]byte(userID), updated)
	})
}

// SetUserNickname 修改昵称。
func (s *Store) SetUserNickname(userID, nickname string) error {
	nickname = strings.TrimSpace(nickname)
	if nickname == "" || len([]rune(nickname)) > 24 {
		return errors.New("昵称长度需为 1-24 个字符")
	}
	return s.db.Update(func(tx *bolt.Tx) error {
		b := tx.Bucket(bucketUsers)
		raw := b.Get([]byte(userID))
		if raw == nil {
			return errNotFound
		}
		u := new(User)
		if err := json.Unmarshal(raw, u); err != nil {
			return err
		}
		u.Nickname = nickname
		updated, _ := json.Marshal(u)
		return b.Put([]byte(userID), updated)
	})
}

// MarkLogin 记录最近一次成功登录的时间、来源与累计次数。
func (s *Store) MarkLogin(userID, ip string) {
	_ = s.db.Update(func(tx *bolt.Tx) error {
		b := tx.Bucket(bucketUsers)
		raw := b.Get([]byte(userID))
		if raw == nil {
			return nil
		}
		u := new(User)
		if err := json.Unmarshal(raw, u); err != nil {
			return nil
		}
		u.LastLoginAt = time.Now().Unix()
		u.LastLoginIP = truncate(ip, 64)
		u.LoginCount++
		updated, err := json.Marshal(u)
		if err != nil {
			return err
		}
		return b.Put([]byte(userID), updated)
	})
}

// ---------- 会话 ----------

const sessionTTL = 30 * 24 * time.Hour

// sessionTouchInterval 是会话续期的最小间隔：超过这个时间没续过才写一次库，
// 避免每个请求都触发一次写事务。
const sessionTouchInterval = int64(time.Hour / time.Second)

func (s *Store) CreateSession(userID, deviceID, ip, ua string) (string, *Session, error) {
	token := randomHex(32)
	now := time.Now()
	session := &Session{
		TokenHash:  hashToken(token),
		UserID:     userID,
		DeviceID:   deviceID,
		CreatedAt:  now.Unix(),
		LastSeenAt: now.Unix(),
		ExpiresAt:  now.Add(sessionTTL).Unix(),
		IP:         truncate(ip, 64),
		UA:         truncate(ua, 200),
	}
	err := s.db.Update(func(tx *bolt.Tx) error {
		raw, _ := json.Marshal(session)
		return tx.Bucket(bucketSessions).Put([]byte(session.TokenHash), raw)
	})
	if err != nil {
		return "", nil, err
	}
	return token, session, nil
}

func (s *Store) GetSession(token string) (*Session, error) {
	var session *Session
	sum := hashToken(token)
	err := s.db.View(func(tx *bolt.Tx) error {
		raw := tx.Bucket(bucketSessions).Get([]byte(sum))
		if raw == nil {
			return errNotFound
		}
		v := new(Session)
		if err := json.Unmarshal(raw, v); err != nil {
			return err
		}
		if v.ExpiresAt < time.Now().Unix() {
			return errNotFound
		}
		session = v
		return nil
	})
	return session, err
}

// TouchSession 做滑动续期：距离上次续期超过一小时才把有效期重新推满 30 天。
func (s *Store) TouchSession(token string) {
	sum := hashToken(token)
	now := time.Now().Unix()
	_ = s.db.Update(func(tx *bolt.Tx) error {
		b := tx.Bucket(bucketSessions)
		raw := b.Get([]byte(sum))
		if raw == nil {
			return nil
		}
		var sess Session
		if err := json.Unmarshal(raw, &sess); err != nil {
			return nil
		}
		if now-sess.LastSeenAt < sessionTouchInterval {
			return nil
		}
		sess.LastSeenAt = now
		sess.ExpiresAt = time.Now().Add(sessionTTL).Unix()
		updated, err := json.Marshal(&sess)
		if err != nil {
			return err
		}
		return b.Put([]byte(sum), updated)
	})
}

// RotateSession 换发新令牌并作废旧令牌，用于 /api/v1/auth/refresh。
func (s *Store) RotateSession(oldToken string) (string, *Session, error) {
	sum := hashToken(oldToken)
	var newToken string
	var out *Session
	err := s.db.Update(func(tx *bolt.Tx) error {
		b := tx.Bucket(bucketSessions)
		raw := b.Get([]byte(sum))
		if raw == nil {
			return errNotFound
		}
		var sess Session
		if err := json.Unmarshal(raw, &sess); err != nil {
			return err
		}
		if sess.ExpiresAt < time.Now().Unix() {
			return errNotFound
		}
		if err := b.Delete([]byte(sum)); err != nil {
			return err
		}
		newToken = randomHex(32)
		sess.TokenHash = hashToken(newToken)
		sess.LastSeenAt = time.Now().Unix()
		sess.ExpiresAt = time.Now().Add(sessionTTL).Unix()
		encoded, err := json.Marshal(&sess)
		if err != nil {
			return err
		}
		if err := b.Put([]byte(sess.TokenHash), encoded); err != nil {
			return err
		}
		out = &sess
		return nil
	})
	if err != nil {
		return "", nil, err
	}
	return newToken, out, nil
}

func (s *Store) DeleteSession(token string) {
	sum := hashToken(token)
	_ = s.db.Update(func(tx *bolt.Tx) error {
		return tx.Bucket(bucketSessions).Delete([]byte(sum))
	})
}

func (s *Store) DeleteSessionsForDevice(userID, deviceID string) {
	_ = s.db.Update(func(tx *bolt.Tx) error {
		b := tx.Bucket(bucketSessions)
		var stale [][]byte
		_ = b.ForEach(func(k, v []byte) error {
			v2 := new(Session)
			if err := json.Unmarshal(v, v2); err == nil {
				if v2.UserID == userID && v2.DeviceID == deviceID {
					stale = append(stale, append([]byte(nil), k...))
				}
			}
			return nil
		})
		for _, k := range stale {
			_ = b.Delete(k)
		}
		return nil
	})
}

func (s *Store) DeleteSessionsForUser(userID string) int {
	removed := 0
	_ = s.db.Update(func(tx *bolt.Tx) error {
		b := tx.Bucket(bucketSessions)
		var stale [][]byte
		_ = b.ForEach(func(k, v []byte) error {
			var sess Session
			if json.Unmarshal(v, &sess) == nil && sess.UserID == userID {
				stale = append(stale, append([]byte(nil), k...))
			}
			return nil
		})
		for _, k := range stale {
			if err := b.Delete(k); err == nil {
				removed++
			}
		}
		return nil
	})
	return removed
}

func (s *Store) ListSessionsForUser(userID string) ([]*Session, error) {
	var out []*Session
	err := s.db.View(func(tx *bolt.Tx) error {
		return tx.Bucket(bucketSessions).ForEach(func(_, v []byte) error {
			var sess Session
			if err := json.Unmarshal(v, &sess); err != nil {
				return nil
			}
			if sess.UserID == userID && sess.ExpiresAt >= time.Now().Unix() {
				out = append(out, &sess)
			}
			return nil
		})
	})
	sort.Slice(out, func(i, j int) bool { return out[i].LastSeenAt > out[j].LastSeenAt })
	return out, err
}

// PruneExpiredSessions 清掉已过期的会话，返回清理条数。
func (s *Store) PruneExpiredSessions() int {
	removed := 0
	now := time.Now().Unix()
	_ = s.db.Update(func(tx *bolt.Tx) error {
		b := tx.Bucket(bucketSessions)
		var stale [][]byte
		_ = b.ForEach(func(k, v []byte) error {
			var sess Session
			if json.Unmarshal(v, &sess) == nil && sess.ExpiresAt < now {
				stale = append(stale, append([]byte(nil), k...))
			}
			return nil
		})
		for _, k := range stale {
			if err := b.Delete(k); err == nil {
				removed++
			}
		}
		return nil
	})
	return removed
}

// ---------- 设备 ----------

func (s *Store) UpsertDevice(userID, deviceID, model, platform, name string) (*Device, error) {
	return s.upsertDevice(userID, deviceID, model, platform, name, false)
}

// RebindDevice 用于登录/注册：密码已验证，允许把同一台设备改绑到当前账号，
// 避免用户换账号后被“设备已被其它账号绑定”永久卡住。心跳仍走严格版本。
func (s *Store) RebindDevice(userID, deviceID, model, platform, name string) (*Device, error) {
	return s.upsertDevice(userID, deviceID, model, platform, name, true)
}

func (s *Store) upsertDevice(userID, deviceID, model, platform, name string, allowRebind bool) (*Device, error) {
	deviceID = strings.TrimSpace(deviceID)
	if len(deviceID) < 4 || len(deviceID) > 128 {
		return nil, errors.New("设备标识不合法")
	}
	var device *Device
	err := s.db.Update(func(tx *bolt.Tx) error {
		b := tx.Bucket(bucketDevices)
		existing := new(Device)
		if raw := b.Get([]byte(deviceID)); raw != nil {
			if err := json.Unmarshal(raw, existing); err != nil {
				return err
			}
			if existing.UserID != userID {
				if !allowRebind {
					return errors.New("设备已被其它账号绑定")
				}
				existing.UserID = userID
				existing.CreatedAt = time.Now().Unix()
			}
		} else {
			existing.ID = deviceID
			existing.UserID = userID
			existing.CreatedAt = time.Now().Unix()
		}
		if model != "" {
			existing.Model = truncate(model, 64)
		}
		if platform != "" {
			existing.Platform = truncate(platform, 32)
		}
		if name != "" {
			existing.Name = truncate(name, 64)
		}
		existing.LastSeen = time.Now().Unix()
		raw, _ := json.Marshal(existing)
		device = existing
		return b.Put([]byte(deviceID), raw)
	})
	return device, err
}

func (s *Store) TouchDevice(deviceID string) {
	_ = s.db.Update(func(tx *bolt.Tx) error {
		b := tx.Bucket(bucketDevices)
		raw := b.Get([]byte(deviceID))
		if raw == nil {
			return nil
		}
		d := new(Device)
		if err := json.Unmarshal(raw, d); err != nil {
			return nil
		}
		d.LastSeen = time.Now().Unix()
		updated, _ := json.Marshal(d)
		return b.Put([]byte(deviceID), updated)
	})
}

func (s *Store) ListDevices(userID string) ([]*Device, error) {
	var devices []*Device
	err := s.db.View(func(tx *bolt.Tx) error {
		return tx.Bucket(bucketDevices).ForEach(func(_, v []byte) error {
			d := new(Device)
			if err := json.Unmarshal(v, d); err != nil {
				return nil
			}
			if d.UserID == userID {
				devices = append(devices, d)
			}
			return nil
		})
	})
	return devices, err
}

func (s *Store) GetDevice(deviceID string) (*Device, error) {
	var device *Device
	err := s.db.View(func(tx *bolt.Tx) error {
		raw := tx.Bucket(bucketDevices).Get([]byte(deviceID))
		if raw == nil {
			return errNotFound
		}
		d := new(Device)
		if err := json.Unmarshal(raw, d); err != nil {
			return err
		}
		device = d
		return nil
	})
	return device, err
}

func truncate(s string, max int) string {
	r := []rune(strings.TrimSpace(s))
	if len(r) > max {
		return string(r[:max])
	}
	return string(r)
}

// ---------- 后台与统计 ----------

// ListAllUsers 供管理后台使用：按创建时间倒序返回全部账号。
func (s *Store) ListAllUsers() ([]*User, error) {
	var users []*User
	err := s.db.View(func(tx *bolt.Tx) error {
		return tx.Bucket(bucketUsers).ForEach(func(_, v []byte) error {
			var user User
			if err := json.Unmarshal(v, &user); err != nil {
				return nil
			}
			users = append(users, &user)
			return nil
		})
	})
	if err != nil {
		return nil, err
	}
	sort.Slice(users, func(i, j int) bool { return users[i].CreatedAt > users[j].CreatedAt })
	return users, nil
}

func (s *Store) ListAllDevices() ([]*Device, error) {
	var devices []*Device
	err := s.db.View(func(tx *bolt.Tx) error {
		return tx.Bucket(bucketDevices).ForEach(func(_, v []byte) error {
			var d Device
			if err := json.Unmarshal(v, &d); err != nil {
				return nil
			}
			devices = append(devices, &d)
			return nil
		})
	})
	if err != nil {
		return nil, err
	}
	sort.Slice(devices, func(i, j int) bool { return devices[i].LastSeen > devices[j].LastSeen })
	return devices, nil
}

func (s *Store) SetUserDisabled(userID string, disabled bool) error {
	return s.db.Update(func(tx *bolt.Tx) error {
		b := tx.Bucket(bucketUsers)
		raw := b.Get([]byte(userID))
		if raw == nil {
			return errNotFound
		}
		var user User
		if err := json.Unmarshal(raw, &user); err != nil {
			return err
		}
		user.Disabled = disabled
		encoded, err := json.Marshal(&user)
		if err != nil {
			return err
		}
		return b.Put([]byte(userID), encoded)
	})
}

// DeleteUser 连同用户名索引、设备与登录态一起删除。
func (s *Store) DeleteUser(userID string) error {
	return s.db.Update(func(tx *bolt.Tx) error {
		users := tx.Bucket(bucketUsers)
		raw := users.Get([]byte(userID))
		if raw == nil {
			return errNotFound
		}
		var u User
		if err := json.Unmarshal(raw, &u); err != nil {
			return err
		}
		if err := users.Delete([]byte(userID)); err != nil {
			return err
		}
		if err := tx.Bucket(bucketUsernames).Delete([]byte(normalizeUsername(u.Username))); err != nil {
			return err
		}
		devices := tx.Bucket(bucketDevices)
		var devKeys [][]byte
		_ = devices.ForEach(func(k, v []byte) error {
			var d Device
			if json.Unmarshal(v, &d) == nil && d.UserID == userID {
				devKeys = append(devKeys, append([]byte(nil), k...))
			}
			return nil
		})
		for _, k := range devKeys {
			_ = devices.Delete(k)
		}
		sessions := tx.Bucket(bucketSessions)
		var sessKeys [][]byte
		_ = sessions.ForEach(func(k, v []byte) error {
			var sess Session
			if json.Unmarshal(v, &sess) == nil && sess.UserID == userID {
				sessKeys = append(sessKeys, append([]byte(nil), k...))
			}
			return nil
		})
		for _, k := range sessKeys {
			_ = sessions.Delete(k)
		}
		return nil
	})
}

func (s *Store) DeleteDevice(deviceID string) error {
	return s.db.Update(func(tx *bolt.Tx) error {
		if err := tx.Bucket(bucketDevices).Delete([]byte(deviceID)); err != nil {
			return err
		}
		// 同时清掉该设备的登录态，避免删了设备仍然在线。
		sessions := tx.Bucket(bucketSessions)
		var stale [][]byte
		if err := sessions.ForEach(func(k, v []byte) error {
			var sess Session
			if json.Unmarshal(v, &sess) == nil && sess.DeviceID == deviceID {
				stale = append(stale, append([]byte(nil), k...))
			}
			return nil
		}); err != nil {
			return err
		}
		for _, k := range stale {
			if err := sessions.Delete(k); err != nil {
				return err
			}
		}
		return nil
	})
}

func (s *Store) CountUsers() int    { return s.countBucket(bucketUsers) }
func (s *Store) CountDevices() int  { return s.countBucket(bucketDevices) }
func (s *Store) CountSessions() int { return s.countBucket(bucketSessions) }

func (s *Store) countBucket(name []byte) int {
	n := 0
	_ = s.db.View(func(tx *bolt.Tx) error {
		return tx.Bucket(name).ForEach(func(_, _ []byte) error {
			n++
			return nil
		})
	})
	return n
}

// ---------- 小时级统计 ----------

// HourStat 是一个自然小时的累计计数，用于后台趋势曲线；保留最近 7 天。
type HourStat struct {
	Hour          int64 `json:"hour"`
	Requests      int64 `json:"requests"`
	Errors        int64 `json:"errors"`
	Registrations int64 `json:"registrations"`
	Logins        int64 `json:"logins"`
	LoginFails    int64 `json:"loginFails"`
	RelaySessions int64 `json:"relaySessions"`
	RelayBytes    int64 `json:"relayBytes"`
}

const statsKeepHours = 7 * 24

func statKey(hour int64) []byte {
	var b [8]byte
	binary.BigEndian.PutUint64(b[:], uint64(hour))
	return b[:]
}

// BumpStat 给当前小时桶的指定字段加 delta，并顺手淘汰 7 天之前的数据。
func (s *Store) BumpStat(field string, delta int64) {
	hour := time.Now().Unix() / 3600
	_ = s.db.Update(func(tx *bolt.Tx) error {
		b := tx.Bucket(bucketStats)
		st := HourStat{Hour: hour}
		if raw := b.Get(statKey(hour)); raw != nil {
			_ = json.Unmarshal(raw, &st)
		}
		switch field {
		case "requests":
			st.Requests += delta
		case "errors":
			st.Errors += delta
		case "registrations":
			st.Registrations += delta
		case "logins":
			st.Logins += delta
		case "loginFails":
			st.LoginFails += delta
		case "relaySessions":
			st.RelaySessions += delta
		case "relayBytes":
			st.RelayBytes += delta
		default:
			return nil
		}
		encoded, err := json.Marshal(&st)
		if err != nil {
			return err
		}
		if err := b.Put(statKey(hour), encoded); err != nil {
			return err
		}
		var stale [][]byte
		_ = b.ForEach(func(k, _ []byte) error {
			if len(k) == 8 && int64(binary.BigEndian.Uint64(k)) < hour-statsKeepHours {
				stale = append(stale, append([]byte(nil), k...))
			}
			return nil
		})
		for _, k := range stale {
			_ = b.Delete(k)
		}
		return nil
	})
}

// ListStats 返回最近 hours 个小时的统计，缺口用零值补齐，方便直接画曲线。
func (s *Store) ListStats(hours int) ([]HourStat, error) {
	if hours <= 0 || hours > statsKeepHours {
		hours = 24
	}
	now := time.Now().Unix() / 3600
	byHour := map[int64]HourStat{}
	err := s.db.View(func(tx *bolt.Tx) error {
		return tx.Bucket(bucketStats).ForEach(func(k, v []byte) error {
			if len(k) != 8 {
				return nil
			}
			var st HourStat
			if err := json.Unmarshal(v, &st); err != nil {
				return nil
			}
			byHour[int64(binary.BigEndian.Uint64(k))] = st
			return nil
		})
	})
	if err != nil {
		return nil, err
	}
	out := make([]HourStat, 0, hours)
	for i := int64(hours - 1); i >= 0; i-- {
		hour := now - i
		if st, ok := byHour[hour]; ok {
			out = append(out, st)
			continue
		}
		out = append(out, HourStat{Hour: hour})
	}
	return out, nil
}
