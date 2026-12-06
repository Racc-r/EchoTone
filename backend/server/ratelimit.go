package main

import (
	"sync"
	"time"
)

// slidingLimiter 按 key 做滑动窗口限流：窗口内命中次数达到 limit 即拒绝。
// 相比固定窗口，它不会在窗口交界处放过两倍流量；并带定期清理，避免 key 无限增长。
type slidingLimiter struct {
	mu      sync.Mutex
	limit   int
	window  time.Duration
	entries map[string]*slidingEntry
	lastGC  time.Time
}

type slidingEntry struct {
	hits []time.Time
}

func newSlidingLimiter(limit int, window time.Duration) *slidingLimiter {
	return &slidingLimiter{
		limit:   limit,
		window:  window,
		entries: make(map[string]*slidingEntry),
		lastGC:  time.Now(),
	}
}

func (l *slidingLimiter) prune(now time.Time, e *slidingEntry) {
	cutoff := now.Add(-l.window)
	keep := e.hits[:0]
	for _, t := range e.hits {
		if t.After(cutoff) {
			keep = append(keep, t)
		}
	}
	e.hits = keep
}

func (l *slidingLimiter) gc(now time.Time) {
	if now.Sub(l.lastGC) < 5*time.Minute {
		return
	}
	l.lastGC = now
	for k, e := range l.entries {
		if len(e.hits) == 0 || now.Sub(e.hits[len(e.hits)-1]) > l.window {
			delete(l.entries, k)
		}
	}
}

// Allow 返回是否放行；被拒绝时同时给出建议的重试等待时间，用于写 Retry-After。
func (l *slidingLimiter) Allow(key string) (bool, time.Duration) {
	now := time.Now()
	l.mu.Lock()
	defer l.mu.Unlock()
	l.gc(now)
	e := l.entries[key]
	if e == nil {
		e = &slidingEntry{}
		l.entries[key] = e
	}
	l.prune(now, e)
	if len(e.hits) >= l.limit {
		wait := e.hits[0].Add(l.window).Sub(now)
		if wait < time.Second {
			wait = time.Second
		}
		return false, wait
	}
	e.hits = append(e.hits, now)
	return true, 0
}

// Reset 在登录成功后清掉该 key 的失败计数。
func (l *slidingLimiter) Reset(key string) {
	l.mu.Lock()
	delete(l.entries, key)
	l.mu.Unlock()
}
