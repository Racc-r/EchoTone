package main

import (
	"encoding/json"
	"fmt"
	"sort"
	"strings"
	"time"

	bolt "go.etcd.io/bbolt"
)

var bucketAudit = []byte("audit")

// auditKeep 是审计日志的保留条数上限，超出后按时间从旧到新淘汰。
const auditKeep = 5000

// AuditEntry 记录一次有安全含义的动作：登录、注册、改密、后台操作、中继拒绝等。
type AuditEntry struct {
	ID     string `json:"id"`
	At     int64  `json:"at"`     // 毫秒时间戳
	Actor  string `json:"actor"`  // user:xxx / admin:xxx / anonymous
	Action string `json:"action"` // auth.register / auth.login / admin.disable_user …
	Target string `json:"target"`
	IP     string `json:"ip"`
	UA     string `json:"ua"`
	Result string `json:"result"` // ok / denied / error
	Detail string `json:"detail"`
}

func auditKey(at int64, id string) []byte {
	return []byte(fmt.Sprintf("%016d_%s", at, id))
}

// AppendAudit 写入一条审计记录，并按上限淘汰最旧的记录。
func (s *Store) AppendAudit(e AuditEntry) {
	if e.At == 0 {
		e.At = time.Now().UnixMilli()
	}
	if e.ID == "" {
		e.ID = randomHex(6)
	}
	e.UA = truncate(e.UA, 200)
	e.Detail = truncate(e.Detail, 300)
	e.Target = truncate(e.Target, 120)
	_ = s.db.Update(func(tx *bolt.Tx) error {
		b := tx.Bucket(bucketAudit)
		raw, err := json.Marshal(&e)
		if err != nil {
			return err
		}
		if err := b.Put(auditKey(e.At, e.ID), raw); err != nil {
			return err
		}
		s.auditCount++
		if s.auditCount <= auditKeep {
			return nil
		}
		over := s.auditCount - auditKeep
		var stale [][]byte
		_ = b.ForEach(func(k, _ []byte) error {
			if len(stale) < over {
				stale = append(stale, append([]byte(nil), k...))
			}
			return nil
		})
		for _, k := range stale {
			_ = b.Delete(k)
			s.auditCount--
		}
		return nil
	})
}

// ListAudit 按时间倒序返回审计记录；action 为空表示不过滤，否则按前缀匹配。
func (s *Store) ListAudit(limit int, action string) ([]*AuditEntry, error) {
	var out []*AuditEntry
	err := s.db.View(func(tx *bolt.Tx) error {
		return tx.Bucket(bucketAudit).ForEach(func(_, v []byte) error {
			var e AuditEntry
			if err := json.Unmarshal(v, &e); err != nil {
				return nil
			}
			if action != "" && !strings.HasPrefix(e.Action, action) {
				return nil
			}
			out = append(out, &e)
			return nil
		})
	})
	if err != nil {
		return nil, err
	}
	sort.Slice(out, func(i, j int) bool { return out[i].At > out[j].At })
	if limit > 0 && len(out) > limit {
		out = out[:limit]
	}
	return out, nil
}
