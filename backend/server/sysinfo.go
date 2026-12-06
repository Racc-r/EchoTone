package main

import (
	"bufio"
	"os"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
)

// HostSnapshot 是本机运行状态的一次采样，全部取自 /proc，不依赖任何外部探针。
type HostSnapshot struct {
	Host       string      `json:"host"`
	Kernel     string      `json:"kernel"`
	Cores      int         `json:"cores"`
	Uptime     int64       `json:"uptime"`
	Load1      float64     `json:"load1"`
	Load5      float64     `json:"load5"`
	Load15     float64     `json:"load15"`
	CPUPercent float64     `json:"cpuPercent"`
	MemTotal   uint64      `json:"memTotal"`
	MemUsed    uint64      `json:"memUsed"`
	MemAvail   uint64      `json:"memAvail"`
	SwapTotal  uint64      `json:"swapTotal"`
	SwapUsed   uint64      `json:"swapUsed"`
	NetRx      uint64      `json:"netRx"`
	NetTx      uint64      `json:"netTx"`
	Disks      []DiskUsage `json:"disks"`
	At         int64       `json:"at"`
}

type DiskUsage struct {
	Mount string `json:"mount"`
	Total uint64 `json:"total"`
	Used  uint64 `json:"used"`
	Free  uint64 `json:"free"`
}

type cpuSample struct {
	total uint64
	idle  uint64
}

// hostMonitor 负责采样与差分：CPU 与网络速率需要两次采样之间的差值。
type hostMonitor struct {
	mu      sync.Mutex
	lastCPU cpuSample
	lastRx  uint64
	lastTx  uint64
	lastAt  time.Time
	disks   []string
}

func newHostMonitor(disks ...string) *hostMonitor {
	if len(disks) == 0 {
		disks = []string{"/"}
	}
	h := &hostMonitor{disks: disks}
	h.lastCPU, _ = readCPU()
	h.lastRx, h.lastTx = readNet()
	h.lastAt = time.Now()
	return h
}

func (h *hostMonitor) Snapshot() HostSnapshot {
	h.mu.Lock()
	defer h.mu.Unlock()

	now := time.Now()
	snap := HostSnapshot{
		Cores: runtime.NumCPU(),
		At:    now.Unix(),
	}
	snap.Host, _ = os.Hostname()
	if raw, err := os.ReadFile("/proc/sys/kernel/osrelease"); err == nil {
		snap.Kernel = strings.TrimSpace(string(raw))
	}
	snap.Load1, snap.Load5, snap.Load15 = readLoad()
	snap.Uptime = readUptime()
	snap.MemTotal, snap.MemAvail, snap.SwapTotal, snap.SwapUsed = readMem()

	if cur, ok := readCPU(); ok {
		totalDelta := cur.total - h.lastCPU.total
		idleDelta := cur.idle - h.lastCPU.idle
		if totalDelta > 0 && cur.total >= h.lastCPU.total && cur.idle >= h.lastCPU.idle {
			snap.CPUPercent = float64(totalDelta-idleDelta) / float64(totalDelta) * 100
		}
		h.lastCPU = cur
	}

	rx, tx := readNet()
	snap.NetRx, snap.NetTx = rx, tx
	if secs := now.Sub(h.lastAt).Seconds(); secs > 0 && rx >= h.lastRx && tx >= h.lastTx {
		snap.NetRx = uint64(float64(rx-h.lastRx) / secs)
		snap.NetTx = uint64(float64(tx-h.lastTx) / secs)
	}
	h.lastRx, h.lastTx, h.lastAt = rx, tx, now

	if snap.MemTotal > snap.MemAvail {
		snap.MemUsed = snap.MemTotal - snap.MemAvail
	}
	for _, path := range h.disks {
		if usage, ok := readDisk(path); ok {
			snap.Disks = append(snap.Disks, usage)
		}
	}
	return snap
}

func readCPU() (cpuSample, bool) {
	f, err := os.Open("/proc/stat")
	if err != nil {
		return cpuSample{}, false
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	if !sc.Scan() {
		return cpuSample{}, false
	}
	fields := strings.Fields(sc.Text())
	if len(fields) < 5 || fields[0] != "cpu" {
		return cpuSample{}, false
	}
	var sample cpuSample
	for i, f := range fields[1:] {
		v, err := strconv.ParseUint(f, 10, 64)
		if err != nil {
			continue
		}
		sample.total += v
		// idle 与 iowait 都算空闲时间。
		if i == 3 || i == 4 {
			sample.idle += v
		}
	}
	return sample, sample.total > 0
}

func readLoad() (float64, float64, float64) {
	raw, err := os.ReadFile("/proc/loadavg")
	if err != nil {
		return 0, 0, 0
	}
	fields := strings.Fields(string(raw))
	if len(fields) < 3 {
		return 0, 0, 0
	}
	parse := func(s string) float64 {
		v, _ := strconv.ParseFloat(s, 64)
		return v
	}
	return parse(fields[0]), parse(fields[1]), parse(fields[2])
}

func readUptime() int64 {
	raw, err := os.ReadFile("/proc/uptime")
	if err != nil {
		return 0
	}
	fields := strings.Fields(string(raw))
	if len(fields) == 0 {
		return 0
	}
	v, _ := strconv.ParseFloat(fields[0], 64)
	return int64(v)
}

func readMem() (total, avail, swapTotal, swapUsed uint64) {
	f, err := os.Open("/proc/meminfo")
	if err != nil {
		return 0, 0, 0, 0
	}
	defer f.Close()
	var swapFree uint64
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		fields := strings.Fields(sc.Text())
		if len(fields) < 2 {
			continue
		}
		v, err := strconv.ParseUint(fields[1], 10, 64)
		if err != nil {
			continue
		}
		switch fields[0] {
		case "MemTotal:":
			total = v * 1024
		case "MemAvailable:":
			avail = v * 1024
		case "SwapTotal:":
			swapTotal = v * 1024
		case "SwapFree:":
			swapFree = v * 1024
		}
	}
	if swapTotal > swapFree {
		swapUsed = swapTotal - swapFree
	}
	return total, avail, swapTotal, swapUsed
}

func readNet() (rx, tx uint64) {
	f, err := os.Open("/proc/net/dev")
	if err != nil {
		return 0, 0
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := sc.Text()
		name, rest, ok := strings.Cut(line, ":")
		if !ok {
			continue
		}
		name = strings.TrimSpace(name)
		if name == "lo" {
			continue
		}
		fields := strings.Fields(rest)
		if len(fields) < 9 {
			continue
		}
		r, err1 := strconv.ParseUint(fields[0], 10, 64)
		t, err2 := strconv.ParseUint(fields[8], 10, 64)
		if err1 == nil && err2 == nil {
			rx += r
			tx += t
		}
	}
	return rx, tx
}

func readDisk(path string) (DiskUsage, bool) {
	var st syscall.Statfs_t
	if err := syscall.Statfs(path, &st); err != nil {
		return DiskUsage{}, false
	}
	bsize := uint64(st.Bsize)
	total := st.Blocks * bsize
	free := st.Bavail * bsize
	used := uint64(0)
	if total > free {
		used = total - free
	}
	return DiskUsage{Mount: path, Total: total, Used: used, Free: free}, true
}
