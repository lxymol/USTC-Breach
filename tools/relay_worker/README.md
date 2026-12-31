# 《科大战境 // USTC: BREACH》零成本 443 云中继部署指南（中国高校校园网实测）

## 为什么高校校园网需要 443 云中继？
经中科大校园网**无代理直连实测**：
1. **无线客户端隔离（AP Isolation）**：同寝室连同一个校园 Wi-Fi 也拦截局域网 IPv4 互访；
2. **IPv4 CGNAT + 对称型 NAT**：纯 IPv4 校园网无法通过 STUN 打洞互通；
3. **封禁非标端口 & 国内 SNI 阻断**：实测 `8084` / `8884` / `11010` 端口全部超时，且 **`*.deno.dev`、`*.workers.dev`、`*.onrender.com` 在国内纯校园网无代理环境下会被 SNI 重置**。

而本游戏内置的 **`USTC2-`（443 `ntfy.sh` 信令 + 教育网 IPv6 双向打洞）** 与 **`USTC3-`（443 WSS 云中继）**：
- 若双方所在高校均具备 **CERNET2 教育网原生 IPv6**（如中科大、清华、北大、上交、浙大等）：**无需部署任何服务器**，直接用默认 `USTC2-` 房间码即可通过 IPv6 双向打洞直连。
- 若希望**全国任何校园网（包括纯 IPv4 对称 NAT / 彻底禁 UDP 的学校）100% 房主一键出码、玩家粘贴即进**，只需将本目录的 1 个中继文件部署到一个**国内校园网可直连的 443 WSS 域名**，然后写入 `data/network_config.json` 推送一个几十 KB 的增量补丁即可！

---

## 国内校园网无代理可直连的 443 部署方式

### 方式 A（推荐）：容器平台一键部署 `Dockerfile`（Zeabur 等国内可直连 HTTPS 443）
本目录已内置零依赖 Python 3 二进制 WebSocket 中继 [local_relay_server.py](./local_relay_server.py) 与 [Dockerfile](./Dockerfile)（自动监听 `$PORT`）：
1. 登录支持国内直连的免费/开发者容器平台（如 **Zeabur** `*.zeabur.app` — 经中科大无代理直连实测可通，或任何自有/学生机 VPS + Caddy/Nginx 443 HTTPS）。
2. 选择从 GitHub 仓库 `lxymol/USTC-Breach` 部署，Root Directory 设为 `tools/relay_worker`（自动识别 `Dockerfile`）。
3. 绑定平台分配的 HTTPS 443 域名（例如 `wss://ustc-breach-relay.zeabur.app`）。

### 方式 B：腾讯云 EdgeOne / 自有域名反代 Deno Deploy (`deno_relay.ts`)
- 若使用 `deno_relay.ts`（Deno Deploy 免费版，每月 100 万请求 + 20 GiB 流量），**切勿直接用 `*.deno.dev` 域名**（国内纯校园网会被重置），请绑定自有域名并通过国内可直连的 CDN / 边缘节点（如腾讯云 EdgeOne Pages/CDN）暴露 `wss://relay.你的域名.com`。

---

## 一键生效（推送几十 KB 增量补丁给所有玩家）

获得任意国内可直连的 `wss://...` 地址后：
1. 填入项目根目录下 `data/network_config.json` 的 `"wss_relay_urls"`：
   ```json
   "wss_relay_urls": [
     "wss://ustc-breach-relay.zeabur.app"
   ]
   ```
2. 将 `version.json` 递增为下一小版本（如 `4.1.1`），提交并推送标签 `v4.1.1`。
3. 所有已下载游戏的玩家打开游戏右上角点 **「一键更新」**（仅几十 KB），之后房主点 **「创建房间」** 会**自动默认启用 443 云中继**并生成 `USTC3-...` 房间码，全国任意高校玩家粘贴该房间码即可 100% 直接进入！
