package main

import (
	"context"
	"crypto/tls"
	"flag"
	"log"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"syscall"
	"time"
)

type Config struct {
	DataDir         string
	HTTPAddr        string
	RelayAddr       string
	PlainAddr       string
	CertFile        string
	KeyFile         string
	Registration    bool
	PublicHost      string
	PublicPort      int
	MetricsToken    string
	MaxRooms        int
	MaxRoomsPerUser int
	RelayIdle       time.Duration
}

func main() {
	cfg := Config{}
	flag.StringVar(&cfg.DataDir, "data", "/srv/echotone/data", "数据目录（独立于其它站点）")
	flag.StringVar(&cfg.HTTPAddr, "http", "127.0.0.1:18082", "API 监听地址（生产由 nginx 反代）")
	flag.StringVar(&cfg.RelayAddr, "relay", "", "可选的直连 TLS 中继监听地址，留空关闭")
	flag.StringVar(&cfg.PlainAddr, "plain", "", "可选的独立健康检查口，留空关闭")
	flag.StringVar(&cfg.CertFile, "cert", "", "TLS 证书；与 -key 同时提供时直接以 HTTPS 提供服务")
	flag.StringVar(&cfg.KeyFile, "key", "", "TLS 私钥；留空则由 nginx 终结 TLS")
	flag.BoolVar(&cfg.Registration, "registration", true, "是否开放注册")
	flag.StringVar(&cfg.PublicHost, "public-host", "echotone.xingchenwang.cn", "对外公布的入口域名")
	flag.IntVar(&cfg.PublicPort, "public-port", 443, "对外公布的入口端口")
	flag.StringVar(&cfg.MetricsToken, "metrics-token", os.Getenv("ECHOTONE_METRICS_TOKEN"), "/metrics 访问令牌，留空则仅后台可读")
	flag.IntVar(&cfg.MaxRooms, "max-rooms", 256, "中继房间总数上限")
	flag.IntVar(&cfg.MaxRoomsPerUser, "max-rooms-per-user", 8, "单账号中继房间上限")
	flag.DurationVar(&cfg.RelayIdle, "relay-idle", 15*time.Minute, "中继房间空闲超时")
	flag.Parse()

	log.SetFlags(log.LstdFlags | log.LUTC)
	log.SetPrefix("[echotone] ")

	if err := os.MkdirAll(cfg.DataDir, 0o750); err != nil {
		log.Fatalf("创建数据目录失败: %v", err)
	}
	store, err := OpenStore(filepath.Join(cfg.DataDir, "echotone.db"))
	if err != nil {
		log.Fatalf("打开数据库失败: %v", err)
	}
	defer store.Close()

	metrics := NewMetrics()
	presence := NewPresence()
	relay := NewRelayServer(store, presence, metrics)
	relay.PublicHost = cfg.PublicHost
	relay.PublicPort = cfg.PublicPort
	relay.MaxRooms = cfg.MaxRooms
	relay.MaxRoomsPerUser = cfg.MaxRoomsPerUser
	relay.IdleTimeout = cfg.RelayIdle

	host := newHostMonitor("/", cfg.DataDir)
	admin := NewAdmin(store, presence, relay, metrics, host, cfg.DataDir)
	api := NewAPI(store, presence, relay, metrics, host, admin, cfg.Registration, cfg.PublicHost, cfg.MetricsToken)

	// 每分钟把请求与错误计数落到小时统计里，避免每个请求都写一次库。
	go func() {
		ticker := time.NewTicker(time.Minute)
		defer ticker.Stop()
		var lastReq, lastErr int64
		for range ticker.C {
			req, errs := metrics.Requests.Load(), metrics.Errors.Load()
			if d := req - lastReq; d > 0 {
				store.BumpStat("requests", d)
			}
			if d := errs - lastErr; d > 0 {
				store.BumpStat("errors", d)
			}
			lastReq, lastErr = req, errs
		}
	}()

	// 每小时清一次过期会话。
	go func() {
		ticker := time.NewTicker(time.Hour)
		defer ticker.Stop()
		for range ticker.C {
			if n := store.PruneExpiredSessions(); n > 0 {
				log.Printf("清理过期会话 %d 个", n)
			}
		}
	}()

	httpServer := &http.Server{
		Addr:              cfg.HTTPAddr,
		Handler:           api.Handler(),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       30 * time.Second,
		WriteTimeout:      60 * time.Second,
		IdleTimeout:       120 * time.Second,
		MaxHeaderBytes:    1 << 16,
	}
	var tlsConfig *tls.Config
	if cfg.CertFile != "" && cfg.KeyFile != "" {
		tlsConfig, err = loadTLSConfig(cfg.CertFile, cfg.KeyFile)
		if err != nil {
			log.Fatalf("加载证书失败: %v", err)
		}
		httpServer.TLSConfig = tlsConfig
	}

	go func() {
		if tlsConfig != nil {
			log.Printf("账号 API 已启动: https://%s", cfg.HTTPAddr)
			if err := httpServer.ListenAndServeTLS("", ""); err != nil && err != http.ErrServerClosed {
				log.Fatalf("API 启动失败: %v", err)
			}
			return
		}
		log.Printf("账号 API 已启动: http://%s（由反向代理终结 TLS）", cfg.HTTPAddr)
		if err := httpServer.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatalf("API 启动失败: %v", err)
		}
	}()

	if cfg.RelayAddr != "" && tlsConfig != nil {
		go func() {
			log.Printf("直连中继已启动: tls://%s", cfg.RelayAddr)
			if err := relay.ListenAndServe(cfg.RelayAddr, tlsConfig); err != nil {
				log.Fatalf("中继启动失败: %v", err)
			}
		}()
	}

	if cfg.PlainAddr != "" {
		plain := &http.Server{
			Addr:              cfg.PlainAddr,
			Handler:           api.HealthHandler(),
			ReadHeaderTimeout: 5 * time.Second,
		}
		go func() {
			if err := plain.ListenAndServe(); err != nil && err != http.ErrServerClosed {
				log.Printf("明文健康检查口已停止: %v", err)
			}
		}()
	}

	log.Printf("对外入口: https://%s:%d · 后台: https://%s/admin/ · 数据目录: %s",
		cfg.PublicHost, cfg.PublicPort, cfg.PublicHost, cfg.DataDir)

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	<-stop
	log.Print("收到退出信号，正在关闭…")

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	if err := httpServer.Shutdown(ctx); err != nil {
		log.Printf("API 关闭超时: %v", err)
	}
	relay.Close()
	log.Print("已安全退出")
}
