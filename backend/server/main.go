package main

import (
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
	DataDir      string
	HTTPAddr     string
	RelayAddr    string
	PlainAddr    string
	CertFile     string
	KeyFile      string
	Registration bool
	PublicHost   string
	PublicPort   int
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
	flag.StringVar(&cfg.PublicHost, "public-host", "127.0.0.1", "对外公布的中继地址")
	flag.IntVar(&cfg.PublicPort, "public-port", 18444, "对外公布的中继端口")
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

	presence := NewPresence()
	relay := NewRelayServer(store, presence)
	relay.PublicHost = cfg.PublicHost
	relay.PublicPort = cfg.PublicPort

	api := NewAPI(store, presence, relay, cfg.Registration)

	httpServer := &http.Server{
		Addr:              cfg.HTTPAddr,
		Handler:           api.Handler(),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       30 * time.Second,
		WriteTimeout:      30 * time.Second,
		IdleTimeout:       120 * time.Second,
	}
	var tlsConfig *tls.Config
	if cfg.CertFile != "" && cfg.KeyFile != "" {
		var err error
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

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	<-stop
	log.Print("收到退出信号，正在关闭…")
	_ = httpServer.Close()
	relay.Close()
}
