# 经 Cloudflare 隧道的节点：能用的搭配

节点只监听本机，由 cloudflared 把 Cloudflare 上的域名接进来，机器不用开端口。客户端一律连 `域名:443`，TLS 由 Cloudflare 提供。

一步建好：`xm tunnel new <预设> <域名>`（面板：隧道页「一键搭建节点」）。预设见 `xm tunnel presets`。
自己配：`xm node add vless --transport <ws|xhttp|httpupgrade> --cloudflare …`，再 `xm tunnel auto <节点> <域名>`。

## 搭配与客户端

实测环境：Xray 26.11.9 服务端，真实 Cloudflare 固定隧道，20 MB 下载 + 3 MB 上传。✓ 实测通过，— 没测，✗ 不支持。

| 协议 | 传输 | VLESS 加密 | Xray 客户端 | mihomo 1.19.35 | sing-box 客户端 |
| --- | --- | --- | --- | --- | --- |
| VLESS | XHTTP packet-up（`auto` 即此项） | ML-KEM-768（默认） | ✓ | ✓ | ✗ |
| VLESS | XHTTP packet-up | 无 | ✓ | ✓ | ✗ |
| VLESS | XHTTP stream-up | ML-KEM-768 | ✓ | ✓ | ✗ |
| VLESS | XHTTP stream-one | ML-KEM-768 | ✓ | ✓ | ✗ |
| VLESS | WebSocket | ML-KEM-768（默认） | ✓ | ✓ | ✗ |
| VLESS | WebSocket | X25519 | ✓ | ✓ | ✗ |
| VLESS | WebSocket | 无 | ✓ | ✓ | 能导出，没实测 |
| VLESS | HTTPUpgrade | ML-KEM-768 | — | ✓ | ✗ |
| VMess | WebSocket（`vmess-ws-cf`） | 不适用 | — | ✓ | — |

sing-box 没有 XHTTP，也不支持 VLESS 加密，所以只剩不加密的 WebSocket。`sb`（sing-box 服务端）的 `vless-ws-cf` 用 sing-box 客户端实测通过。

## 隐藏域名（ECH）

`xm node set <节点> --cloudflare-ech on`（面板节点表单「隐藏域名（ECH）」），默认关。开启后客户端握手时露出的是 `cloudflare-ech.com`，抓包看不到自己的域名；Cloudflare 这边不用设置。

- Xray、mihomo 1.19.35 客户端实测可用。sing-box 能导出，没实测。
- 经 Sub-Store：mihomo 的文件会带上；Surge 的文件里这个节点会消失（Surge 只接受写死的 ECH 配置，而 Cloudflare 的会轮换）。
- 客户端要先用 DoH（223.5.5.5）查一次 ECH 配置，查不到就连不上。

## 隐蔽优先

`xm tunnel new vless-stealth <域名>`，或面板添加节点时选「隐蔽优先（Cloudflare）」再建隧道：XHTTP packet-up + ECH + XMUX 单连接（`maxConnections: 1`）。外面只看到有人用一条连接访问 Cloudflare 上的某个网站。mihomo 1.19.36 和 FlClash 内核在固定隧道上实测可用。Cloudflare 自己仍知道域名、流量大小和来源 IP。

Cloudflare 对普通 HTTP 响应的单条流在远距离下限速：新加坡到美东实测约 19 Mbps，隧道后面换成普通文件服务也一样，与 Xray、HTTP/2 / HTTP/3、隧道用 QUIC 都无关；32 条流合计仍有 600 Mbps 以上。WebSocket 不受这个限制，同一路线单条流约 280 Mbps。

要隐藏域名又要单线程快，用 `xm tunnel new vless-ws-ech <域名>`（「隐蔽 + 快速」）：WebSocket + ECH，抓包同样看不到域名，但每个代理连接各开一条到 Cloudflare 的连接。

客户端地址仍是域名时，连接前的普通 DNS 查询会露出它；设了优选 IP（面板「CF 优选」或 `xm tunnel preferred`）就不会查。

## 限制

- Quick Tunnel（trycloudflare.com）跑不通 XHTTP，要用固定隧道。
- XHTTP 的 stream-up、stream-one 要在 Cloudflare 该域名的「网络」里打开 gRPC；没开时只有 packet-up 能用。脚本会让 cloudflared 用 HTTPS + HTTP/2 回源，不用另外设置。
- 节点自身不能再套 TLS 或 Reality，传输只能是 ws、xhttp、httpupgrade；gRPC、raw 不行。
- FinalMask 只有 fragment 能过 Cloudflare（Xray 客户端实测）；sudoku 实测不通，其余类型未测，一律拒绝。
- 一条隧道只带一个节点；`tunnel new` 在已有隧道时会拒绝。
- VLESS 加密后 Cloudflare 看不到内容和目标地址，但能看到流量大小、时间和来源 IP。
- 临时隧道（trycloudflare）的数据通路没有验证过。
