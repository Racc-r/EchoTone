package main

import "strings"

// AuditRemoteFile 是远程分享服务端审核入口。局域网审核在前端完成；
// 远程文件、好友关系、中继转发与会话记录均由后端服务管理。普通用户与会员使用同一套审核规则。
func AuditRemoteFile(fileName string, size int64) string {
	name := strings.ToLower(strings.TrimSpace(fileName))
	blocked := []string{
		"赌博",
		"色情",
		"成人",
		"暴力",
		"违禁",
		"盗版",
		"破解",
		"黑客",
		"违禁品",
	}
	for _, keyword := range blocked {
		if strings.Contains(name, strings.ToLower(keyword)) {
			return "该文件包含违规内容，已被拦截，无法发送。"
		}
	}
	return ""
}
