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

// 账号、设备与登录会话都落在独立 bbolt 文件里，和服务器上其它站点不共享任何数据。
var (
	bucketUsers     = []byte("users")
	bucketUsernames = []byte("usernames")
	bucketDevices   = []byte("devices")
	bucketSessions  = []byte("sessions")
	bucketFriends   = []byte("friends")
)

var errNotFound = errors.New("not found")

type User struct {
	ID           string `json:"id"`
	Username     string `json:"username"`
	Nickname     string `json:"nickname"`
	PasswordHash string `json:"passwordHash"`
	Tier         string `json:"tier"`
	CreatedAt    int64  `json:"createdAt"`
	Disabled     bool   `json:"disabled"`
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
	TokenHash string `json:"tokenHash"`
	UserID    string `json:"userId"`
	DeviceID  string `json:"deviceId"`
	CreatedAt int64  `json:"createdAt"`
	ExpiresAt int64  `json:"expiresAt"`
}

type Store struct {
	db *bolt.DB
}

func OpenStore(path string) (*Store, error) {
	db, err := bolt.Open(path, 0o600, &bolt.Options{Timeout: 5 * time.Second})
	if err != nil {
		return nil, err
	}
	err = db.Update(func(tx *bolt.Tx) error {
		for _, name := range [][]byte{bucketUsers, bucketUsernames, bucketDevices, bucketSessions, bucketFriends} {
			if _, err := tx.CreateBucketIfNotExists(name); err != nil {
				return err
			}
		}
		return nil
	})
	if err != nil {
		_ = db.Close()
		return nil, err
	}
	return &Store{db: db}, nil
}

func (s *Store) Close() error { return s.db.Close() }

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
		Tier:         "none",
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

func (s *Store) SetUserTier(userID, tier string) error {
	switch tier {
	case "none", "monthly", "annual":
	default:
		return errors.New("会员档位不合法")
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
		u.Tier = tier
		updated, _ := json.Marshal(u)
		return b.Put([]byte(userID), updated)
	})
}

func (s *Store) AddFriend(userID, friendID string) error {
	if userID == "" || friendID == "" || userID == friendID {
		return errors.New("好友标识不合法")
	}
	return s.db.Update(func(tx *bolt.Tx) error {
		b := tx.Bucket(bucketFriends)
		friends, err := readFriendList(b.Get([]byte(userID)))
		if err != nil {
			return err
		}
		for _, existing := range friends {
			if existing == friendID {
				return nil
			}
		}
		friends = append(friends, friendID)
		raw, _ := json.Marshal(friends)
		return b.Put([]byte(userID), raw)
	})
}

func (s *Store) ListFriends(userID string) ([]string, error) {
	var friends []string
	err := s.db.View(func(tx *bolt.Tx) error {
		var err error
		friends, err = readFriendList(tx.Bucket(bucketFriends).Get([]byte(userID)))
		return err
	})
	return friends, err
}

func readFriendList(raw []byte) ([]string, error) {
	if len(raw) == 0 {
		return []string{}, nil
	}
	var friends []string
	if err := json.Unmarshal(raw, &friends); err != nil {
		return nil, err
	}
	return friends, nil
}

// ---------- 会话 ----------

const sessionTTL = 30 * 24 * time.Hour

func (s *Store) CreateSession(userID, deviceID string) (string, *Session, error) {
	token := randomHex(32)
	session := &Session{
		TokenHash: hashToken(token),
		UserID:    userID,
		DeviceID:  deviceID,
		CreatedAt: time.Now().Unix(),
		ExpiresAt: time.Now().Add(sessionTTL).Unix(),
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
