# Changelog

xray-manager 由 sb-manager 0.1.0-alpha.82 拆分而来，此后独立编号；之前的历史见 sb-manager 仓库。

## Unreleased

## 0.1.0-alpha.105

- 修复部分机器的维护、健康检查和流量同步定时任务停摆、再也不运行的问题；更新后自动恢复。
- 核心更新检查改到北京时间 4–6 点。
- 新配置还没生效时再次更新脚本，不会再漏掉它。

## 0.1.0-alpha.104

- 空闲的连接保留 1 小时，以前 5 分钟就断；WebSocket 节点每 30 秒发一次心跳，不再被 Cloudflare 当成空闲连接断开。
- 更新脚本带来的新配置等到北京时间 4–6 点（或下次改节点时）才生效，更新时不断开连接。

## 0.1.0-alpha.103

- 更新中途失败会自动回到上一版并启动核心；以前有几种失败会让核心一直停着。
- 一个域名续签失败不再连累其他域名；上次没能启用的新证书会补上。
- 重建 Cloudflare 隧道时先建好新的再删旧的，失败就保持原样；托管隧道的路由会跟着节点改端口。
- 防火墙改动没确认就重启的机器，开机后自动撤销；读不到另一个脚本的节点端口时不再改防火墙。
- 操作失败时不再重启没有变化的隧道和 443 分流。
- 读取命令不用等正在进行的操作，状态和分享列表读得更快；`xm firewall undo` 随时能用。
- 状态里显示可更新的 Xray 版本。

## 0.1.0-alpha.102

- 防火墙可以选择放行哪些端口：`xm firewall ports --all` 列出所有对外端口，`xm firewall ufw --only <端口>` 只开放 SSH、80、443、节点和选中的端口，Docker 发布的端口也一并管住。3 分钟内没有 `xm firewall confirm` 就自动撤销。
- 修复旧 UFW 规则残留时启用防火墙会断开整台机器的问题。
- 修改节点的端口或传输方式后，它的 Cloudflare 隧道自动跟上；更新不了时撤回修改。
- 分享用户可以只给 Cloudflare 节点（面板「分享」里的开关）。

## 0.1.0-alpha.101

- 新增「隐蔽 + 快速」模板：WebSocket + Cloudflare + 隐藏域名（ECH）。远距离单线程下载比「隐蔽优先」快十倍以上，代价是每个连接各开一条。用 `xm tunnel new vless-ws-ech <域名>`，面板的「一键搭建节点」和「常用组合」里也有。

## 0.1.0-alpha.100

- 新增「隐蔽优先」模板：XHTTP packet-up + Cloudflare + 隐藏域名（ECH）+ 单连接。一步建好用 `xm tunnel new vless-stealth <域名>`（面板：隧道页「一键搭建节点」），添加节点的「常用组合」里也有。

## 0.1.0-alpha.99

- 所有协议的节点用户都不能通过节点访问这台机器自己的 127.0.0.1、内网和云厂商元数据地址；Tunnel 节点和按 IP 写的直连规则不受影响。
- 更新包带签名：下载后先核对签名和每个文件，没有签名、被改过或比已装版本旧的一律不执行。
- 通知的 Token 和 Webhook 地址不再出现在进程参数里；日志目录不再能被内核账户改写；下载来的 Caddy 用低权限检查。

## 0.1.0-alpha.98

- 分享用户：`guest list --json` 多了每个人当前的来源 IP（`ips`），名单里可以给某个人禁止若干来源地址（`blocked`），只影响他自己，改动时不重启内核。
- 只改路由规则时直接在运行中的 Xray 里替换，不再重启（用了负载均衡的除外）。

## 0.1.0-alpha.97

- 把带有 Shadowsocks 2022（AES）节点的机器分享给朋友时，节点会自动切到多用户模式，每人一把独立密钥；切换后你自己的链接会变，更新订阅即可。

## 0.1.0-alpha.96

- 分享用户的流量读数每次被读取时就入账，Xray 意外重启最多丢一分钟的计数。

## 0.1.0-alpha.95

- 新增 `xm guest`：网页面板「分享」页给每个朋友在这台机器上建一套独立密码，按人统计流量，可以单独停用；管理员自己的链接、订阅和 Sub-Store 来源里不包含它们。

## 0.1.0-alpha.94

- 修复 `xm unlock` 提示「未知命令」，以及旧版 jq（1.5 / 1.6）上检测出错。
- 修复旧版 jq（1.5 / 1.6）上「证书状态」和「网站共用 443」报错。

## 0.1.0-alpha.93

- 新增 `xm unlock`：检测这台机器能不能用 ChatGPT、Claude、Gemini、Netflix、YouTube Premium、TikTok。

## 0.1.0-alpha.92

- `xm share ID --json`：一次给出分享链接和各客户端配置文件的内容，面板的分享窗口用它显示二维码和下载按钮。
- 共用模块与 sb-manager 0.1.0-alpha.162 同步。

## 0.1.0-alpha.91

- WireGuard 和 MASQUE 节点不进 Sub-Store 是正常的，不再作为“订阅缺少节点”提示；机器上只有这类节点时，中心同步也不再报错。
- 共用模块与 sb-manager 0.1.0-alpha.161 同步。

## 0.1.0-alpha.90

- 适配 Xray 26.12.22：它不再接受旧写法的客户端配置（`vnext` / `servers`），以前导出的 Xray JSON 在新核心上无法启动。现在一律输出新写法，旧核心同样可用；已保存的自定义出站、出站订阅和节点扩展里的旧写法自动转换。
- 新增多路复用（VLESS / VMess，写进客户端配置）、TURN 中转、XDrive（Google Drive / S3）、XHTTP 的 H2 窗口与并发流，以及 xmc 的填充步骤、外置登录、协议版本、信道名和 xdns 的编码字符表，面板表单里都有。
- 客户端启用了多路复用的节点不再被 sing-box / mihomo / 分享链接排除：这是客户端自己的选择，不影响连接。
- xmc 与 XDrive 的数据格式在 Xray 26.12.22 改变，服务端和客户端要一起更新。

## 0.1.0-alpha.89

- 增加、修改、删除节点或用户时不再重启 Xray：只替换有变化的入站，其他节点的连接不断。被删除或停用的用户、节点，已有连接立即切断。路由、出站、日志等其他设置变化仍需重启；在线更新失败时自动改为重启。
- 更新脚本不再断开节点：核心程序、服务定义和配置都没有变化时，核心、Cloudflare Tunnel 和 Nginx 复用入口保持运行；以前每次更新（包括每日自动更新）都会先停再启。
- 证书续期只重新加载用到该证书的节点，不再重启 Xray。
- 443 复用入口（Nginx）的路由变化改为平滑重载，不再先停后启；端口不变时已有连接保留。
- Xray 的 API 从 `127.0.0.1` 端口改为仅 root 和服务用户可访问的 unix socket；本版更新时 Xray 会重启一次。移除本来就无法使用的 `xm xray api-port`。

## 0.1.0-alpha.88

- `xm firewall ufw --listening`：启用 UFW 前先放行本机正在对外使用的所有端口，现有服务不会中断；配合 `--dry-run` 可先看清单。
- 面板可以直接处理脚本报告的问题：`xm panel schema` 新增 `fixes`，按问题代码给出处理命令。
- 修复：`xm firewall status` 把未启用的 UFW 显示成运行中。

## 0.1.0-alpha.87

- 一键搭建的「VLESS + XHTTP」节点默认带请求混淆：会话 ID、序号和填充都放进 Cookie，键名每个节点随机，请求路径固定不变。
- 修复：Alpine 上添加带 VLESS 加密（ML-KEM-768）的节点失败。

## 0.1.0-alpha.86

- 文档与面板说明：ECH 开启后 Surge 的订阅里不会有该节点；实测结果写进 docs/CLOUDFLARE_TUNNEL.md。

## 0.1.0-alpha.85

- 新增：经 Cloudflare 的节点可以开 ECH（`--cloudflare-ech on`，面板「隐藏域名（ECH）」），客户端握手时只露出 cloudflare-ech.com，不露出自己的域名。分享链接、Xray、mihomo、sing-box 导出都会带上。

## 0.1.0-alpha.84

- 修复：删除或停用机器上最后一个节点后，中心 Sub-Store 的来源没有被清空，订阅里留下一个已经不存在的节点。

## 0.1.0-alpha.83

- 面板「一键搭建节点」的节点名称默认填成「地区 + 机器名」（如 `SG Oracle lingyun`），不再落到协议默认名。

## 0.1.0-alpha.82

- 新增 `xm tunnel new <PRESET> <DOMAIN> [--name N] [--address A]`：选一种预设、给一个域名，一步建好经 Cloudflare 的节点和固定隧道，失败时撤销刚加的节点；`xm tunnel presets [--json]` 列出预设（`vless-xhttp`、`vless-ws`、`vless-ws-plain`、`vmess-ws`）。面板隧道页新增「一键搭建节点」。

## 0.1.0-alpha.81

- 新版 VLESS 的 Cloudflare 选项覆盖 WS、XHTTP、HTTPUpgrade。CF 优选支持匹配多域名 Tunnel 路由的 VLESS、VMess，保留手动入口。

## 0.1.0-alpha.80

- CF 穿透节点支持统一优选入口，保留手动地址，变更后自动同步订阅。

## 0.1.0-alpha.79

- 修复：`xm node add vless --cloudflare --domain D` 的分享链接连接地址是本机 IP 而不是域名；隧道写入的域名也不再会被公网 IP 自动更新覆盖。

## 0.1.0-alpha.78

- `xm tunnel auto` 和 `xm tunnel quick` 在本机还没有 cloudflared 时自动安装，不再要求先运行 `xm cloudflared install`。

## 0.1.0-alpha.77

- 经 Cloudflare 的 VLESS 节点：FinalMask 的 TCP 伪装只允许分片（fragment），其他类型（如 Sudoku）过不了 Cloudflare，保存时直接报错。

## 0.1.0-alpha.76

- 经 Cloudflare 的 VLESS 节点默认启用 VLESS 加密（ML-KEM-768），Cloudflare 解开 TLS 后看到的仍是密文；`--vless-auth none` 可关闭，`--vless-auth x25519` 换算法。路径未指定或为 `/` 时改为随机路径。
- `xm node add vless-ws-cf` 现在等同于 `xm node add vless --transport ws --cloudflare`（因此也带加密）；表单里的「VLESS + WS（Cloudflare）」类型并入 VLESS 的「WebSocket + Cloudflare 隧道」预设。已有的 `vless-ws-cf` 节点不受影响。

## 0.1.0-alpha.75

- 经 Cloudflare 的 VLESS 节点：端口填 443（表单默认值）时改为自动选一个本机端口，避免与已占用的 443 冲突。

## 0.1.0-alpha.74

- 经 Cloudflare 的 XHTTP 节点放开 stream-up / stream-one：cloudflared 改用 HTTPS + HTTP/2 回源（节点在本机带一张自签证书，`xm tunnel auto|quick` 自动配置，手动绑定时按提示在控制台打开 No TLS Verify 和 HTTP2 connection）。这两种模式还需要在 Cloudflare 该域名的「网络 → gRPC」打开；auto / packet-up 不需要。
- 上一版已建好隧道的 XHTTP 节点升级后需重新执行一次 `xm tunnel auto`。

## 0.1.0-alpha.73

- VLESS 节点新增 `--cloudflare`：传输为 WebSocket / XHTTP / HTTPUpgrade 的普通 VLESS 节点可以经 Cloudflare Tunnel 或 CDN 对外服务（只在本机监听，分享链接指向域名 443 + TLS），传输的全部参数照常可配；XHTTP 模式限 auto / packet-up（Cloudflare Tunnel 不支持流式上行，auto 在链接里写成 packet-up）。表单新增对应开关和两个预设。
- 移除上一版的 `vless-xhttp-cf` 类型，改用 `xm node add vless --transport xhttp --cloudflare`。
- 新增 `xm tunnel nodes [--json]`，列出能走 Cloudflare Tunnel 的节点；面板隧道页的节点下拉改用它。
- 修复：`xm tunnel auto|quick|setup` 对不存在或不支持的节点会继续执行；菜单「VMess + WebSocket + Cloudflare Tunnel」实际添加的是普通 VMess。

## 0.1.0-alpha.72

- 新增节点类型 `vless-ws-cf` 与 `vless-xhttp-cf`（VLESS + WebSocket / XHTTP，经 Cloudflare Tunnel 或 CDN）：`xm node add vless-ws-cf|vless-xhttp-cf`，用法与 `vmess-ws-cf` 相同，可直接用 `xm tunnel auto`。XHTTP 分享链接使用 packet-up 模式，不生成 sing-box 客户端配置。`schemas/node-form.json` 同步新增这两种类型。

## 0.1.0-alpha.71

- 新增 `xm tunnel auto <节点> <域名>`：用已保存的 Cloudflare API Token 自动建隧道、配置回源和 DNS，不用再打开 Cloudflare 控制台；Token 需加「账户 → Cloudflare Tunnel → 编辑」。停用隧道或删节点时自动清理。菜单「CF Tunnel」第 3 项改为一键固定隧道，其后各项顺延。
- 删除正在走隧道的节点时一并停止 cloudflared。

## 0.1.0-alpha.70

- 面板功能页的文字精简：标题去掉括号里的补充（「Reality 偷自己」「TLS 节点共用 443」），说明缩成一行，其余细节放进 `help`，由面板在需要时展开。
- 核心「状态」在面板里显示为中文（如「未运行（没有节点）」）；「服务」卡片的「查看日志」固定显示为按钮（`menu: false`）。
- `schemas/panel.json` 新增两个可选提示：区块的 `help`、动作的 `menu`。不影响命令和输出。

## 0.1.0-alpha.69

- 新建或编辑入站时可单独关闭中心 Sub-Store 同步。关闭最后一个入站时清空已推送的链接，保留来源设置。

## 0.1.0-alpha.68

- systemd 维护任务首次触发时间从开机后 5 分钟提前到 30 秒，等待网络就绪后检查公网 IPv4，后续仍每 15 分钟运行。OpenRC 调度不变。

## 0.1.0-alpha.67

- 继续与 sb-manager 合并源码：另有 20 个模块（证书、状态、节点、导出、订阅、Sub-Store、OpenList、Reality 回源、管理脚本更新、卸载、维护、菜单等）里与内核无关的函数改为共用，这些文件由 sbmanager 仓库的 `./sync-shared.sh` 生成；随内核而异的函数移到同名的 `lib/*_engine.sh`，由对应模块自动加载，仍在本仓库维护。命令、参数和输出不变。
- 面板功能页定义里两边相同的 14 个区块和节点操作移到 `schemas/panel-shared.json`（同样由 sbmanager 生成），`xm panel schema` 输出时拼回，输出内容不变。
- 新增内部变量 `SBM_PRODUCT_TITLE` / `SBM_SUBSTORE_DEFAULT_PORT` / `SBM_MANAGER_UPDATE_UNIT`，`SBM_REALITY_ORIGIN_XVER` 的默认值移到 `lib/common_engine.sh`。清理任务顺带删除名为 `sing-box.*` 的过期临时目录（本产品不会产生）。

## 0.1.0-alpha.66

- 与内核无关的 33 个模块（BBR / TCP 调优、防火墙、Caddy、隧道、通知、网站共用 443、流量统计、健康检查等）改为与 sb-manager 共用同一份源码：这些文件由 sbmanager 仓库的 `./sync-shared.sh` 生成（文件第二行有标记），不要在本仓库直接修改。使用上没有变化。
- 为此新增内部变量 `SBM_CORE_LABEL` / `SBM_CORE_BIN` / `SBM_CORE_LOG` / `SBM_CORE_ERROR_LOG`。TCP 调优写配置时的临时文件名前缀由 `.sb-tcp` 改为 `.xm-tcp`。

## 0.1.0-alpha.65

- Reality 节点的握手目标在外部（不是本机回落入口）时，生成的 Xray 配置自动带回落限速：未认证的连接前 512 KB 不限，之后上下行各 32 KB/s（`limitFallbackUpload` / `limitFallbackDownload`），防止别人借这台服务器做中转刷流量。打开网页和探测不受影响；「偷自己」节点的回落只到本机网站，不限速。节点扩展里手动设置的数值优先。
- 新建 Reality 节点或修改握手目标时，目标解析到 Cloudflare 就拒绝（会被当成 Cloudflare 中转刷流量）；已有节点不受影响。

## 0.1.0-alpha.64

- 面板「与本机网站共用 443」表单改成看得懂的样子：伪装网站从手填改为下拉选择，选项由新增的 `xm reality scan --json` 给出（本机直连的网站，以及 DNS 凭据能管理的每个 Cloudflare 区域下的新子域名 `static.区域`，解析和证书自动处理）；说明、字段名和确认文字改成大白话，字段顺序为伪装网站 / 节点 / 跳转地址。

## 0.1.0-alpha.63

- 面板「查看本机网站」（`reality scan`）点了没反应：它缺少 `show`，被当成静默开关执行，扫描结果不显示。现在在弹窗里显示结果。

## 0.1.0-alpha.62

- `xm reality status --json` 改为看 443 上是否有 Caddy/Nginx 来决定是否提供「一键建站」（只读 `ss` 和状态，更快）；0.1.0-alpha.61 的 sb 缺少本机网站检测函数，会在已有网站的机器上误报可以一键建站。

## 0.1.0-alpha.61

- 面板功能页整理（`schemas/panel.json`）：「Reality 伪装站」改为「Reality 偷自己（用本机网站伪装）」，只放 Reality 相关按钮，
  显示当前方式、伪装域名、节点和占用 443 的网站程序；「一键建站」只在本机还没有网站时出现，有网站时主按钮是「与本机网站共用 443」。
  「443 端口复用」与「与现有网站共用 443」合并为「TLS 节点共用 443（Reality 不需要）」。
- 新增 `xm reality status --json`（mode / domain / node_id / server / web_server / offer_setup；web_server 是占用 443 的 Caddy 或 Nginx），供面板判断显示哪些按钮。
- `xm mux setup` 在 Caddy 机器上不再把现有 Caddy 换成带 L4 插件的版本（官方构建接口已无法提供，返回 400，且会替换官方 APT 版 Caddy），
  改为直接提示：Reality 节点用 `xm reality attach`，其他 TLS 节点用独立端口。已带 L4 的 Caddy 照常接入；移除 `--build-caddy` 本机编译。

## 0.1.0-alpha.60

- 修复 Nginx 方式接入时证书检查总失败并回滚：Nginx 回落入口要求 PROXY 头，`reality attach` 与健康检查现在带上它（curl `--haproxy-protocol`）。

## 0.1.0-alpha.59

- `xm reality attach` 支持 Nginx 网站：在 nginx.conf 的 http 块里加一行带标记的 include，回落入口 `127.0.0.1:端口`
  上只有直连本机的网站和伪装域名完成握手（PROXY 协议，网站拿到访客真实 IP），其他名字由 `ssl_reject_handshake` 拒绝，
  不出示任何证书。`nginx -t` 通过后才 reload，失败整体回滚，`xm reality detach` 原样撤掉。新子域名做伪装时证书由
  `xm cert`（Cloudflare DNS）签发，续期后自动 reload Nginx。需要 Nginx 1.19.4 以上。`scan`/`resync` 同样支持 Nginx。
- Caddy 方式的伪装子域名证书不再只允许 TLS-ALPN 验证，80 端口的 HTTP 验证也可用，签发更稳。

## 0.1.0-alpha.58

- Reality 与网站共用 443 改为直接用本机已有的 Caddy，不再另起一个伪装站 Caddy，也不再安装 Caddy：
  `xm reality attach 伪装域名 [--node ID] [--redirect URL]`（面板「Reality 伪装站 → 与本机网站共用 443」，菜单 `reality → 7`）。
  同一台机器上套 Cloudflare 和不套的网站可以混用：Cloudflare 来源的 443 照常进网站，其他来源进 Reality；未认证连接经
  PROXY 协议（Xray `xver` 2）交给 Caddy 新增的本机回落入口，直连本机的网站在那里照常打开并保留访客真实 IP，
  套 Cloudflare 或指向别处的网站只给占位证书。伪装域名可用直连本机的网站，或新的灰云子域名（Caddy 申请证书）。
  Caddyfile 的修改带标记并记录，`xm reality detach` 原样撤掉；修改后先 `caddy validate`、失败整体回滚。
- 新增 `xm reality scan`（列出本机网站及是否套 Cloudflare）和 `xm reality resync`（接入之后新加的直连网站）；
  每日维护自动给新加的 Cloudflare 网站补上占位证书，健康检查提示未接入的直连网站。需要 Caddy 2.7 以上；Nginx 随后支持。
- `xm reality setup 域名 --cloudflare-origin` 现在等同于 `attach`；alpha.57 方式的入口仍可查看和解除，健康检查提示改用新方式。

## 0.1.0-alpha.57

- Reality 新增「网站在 Cloudflare 后」方式：`xm reality setup 伪装域名 --cloudflare-origin [--node ID] [--redirect URL]`，
  面板「Reality 伪装站」里同名一项，菜单 `reality → 7`。适用于本机网站都套 Cloudflare、源站只放行 Cloudflare 的机器：
  网站继续占用 443，nftables 只把非 Cloudflare 来源的 443 重定向给 Reality 节点（对外端口 443），直连节点端口丢弃；
  未认证连接交给只认伪装域名的独立本机 Caddy（证书走 TLS-ALPN 自动续期），探测者看不到网站证书。
  一次完成灰云 DNS（有 Cloudflare 凭据时）、节点、重定向、开机加载、UFW 放行和伪装站，失败整体回滚；
  Cloudflare 地址段随每日维护更新，重定向表丢失时自动重新加载。`xm reality status` 与健康检查会报告重定向规则缺失、
  UFW 没有放行节点端口（例如整理防火墙时被删）、伪装站停止或证书将过期。`xm reality detach` 全部撤掉并删除脚本添加的 DNS 记录。

## 0.1.0-alpha.56

- 每日证书续签检查（`xm cert renew`，定时器 `xm-acme-renew`）不再无条件重启 Xray：只有 acme.sh 真正换了证书时才重新部署并重启。
  之前每天都会重启一次，所有客户端连接（尤其 AnyTLS 这类长连接复用）在随机时间整体断开。

## 0.1.0-alpha.55

- 节点新增「对外端口」：`xm node add … --public-port N`、`xm node set ID --public-port N|none`，表单「高级」里同名一项。
  分享链接、订阅、Sub-Store 和各客户端配置写这个端口，Xray 仍监听节点自己的端口。用于本机防火墙把公网端口重定向到节点端口的场景，
  例如网站只放行 Cloudflare、其余来源的 443 由 nftables 重定向给 Reality 节点。与节点端口相同或填 `none` 即清除；TCP/SNI 复用的路由仍以复用入口端口为准。

## 0.1.0-alpha.54

- 出站订阅：导入带 `fm=`（FinalMask，如 Sudoku、分片）的 VLESS / Trojan 分享链接时保留这份设置；此前会被丢掉，生成的出站连不上对端。
  `fm` 无效（不是 JSON 对象，或含有 tcp / udp / quicParams 以外的内容）的链接会被跳过并说明原因。

## 0.1.0-alpha.53

- `xm node list --json` 遮蔽节点扩展里的私钥（VLESS decryption、ECH 服务端密钥、ML-DSA-65 种子、Reality 私钥、内联证书私钥）：只显示它们存在，不输出内容；`xm node show` 不受影响。
  带有遮蔽值的扩展不能写回（会被拒绝），修改请用扩展补丁参数。
- 记录最近一次 Sub-Store 导出时被跳过的节点及原因（`exports/substore.excluded`）：`xm status` 的异常列表里出现 `substore_excluded` 警告，
  `xm node list --json` 给这些节点加上 `substore_excluded`。端口转发节点本来就没有客户端，不计入。
- 导出放宽：客户端不带也不影响连通的设置不再让节点被整个拒绝——WebSocket 心跳、mKCP 的容量 / 窗口等本地调优、Hysteria 传输的 UDP 空闲超时、
  XHTTP 的服务端选项（缓存上传数、stream-up 保活、请求头上限、SSE 头）。这些节点现在可以生成分享链接并进入 Sub-Store；其余无法表达的设置仍会让导出拒绝该节点。
  已用「分享链接还原成客户端再跑流量」验证。

## 0.1.0-alpha.52

- `xm node set` 新增 `--xray-inbound-patch` / `--xray-outbound-patch`：只改扩展里的几项（`{"set":{"a.b":值},"unset":["c.d"]}`），不必回传整段扩展；
  网页面板编辑节点时改用它，命令和执行记录里不再出现扩展中的私钥。
- `xm --dry-run node add …`：预检。校验参数、生成配置并交给内核检查，然后列出哪些客户端能用这个节点，不保存任何改动；域名还没有证书时跳过内核检查并说明。
- `xm node compat ID [--json]`：逐个尝试导出，列出分享链接 / Sub-Store、sing-box、mihomo、Xray 内核 能否使用这个节点及原因；功能页的节点菜单里新增「客户端兼容性」。
- `xm node schema`：新增 `patch_flags`、`check`、协议的 `presets`（常用组合）与字段的 `when_any`（多组显示条件之一）。
- `--vless-auth-mode native|xorpub|random`：VLESS 加密的握手外观；更换密钥对时保留节点原来的模式。表单新增「加密外观」。
- 表单：VLESS 加密 + 无安全层 + RAW 时可以选 Vision。

## 0.1.0-alpha.51

- `xm node schema`：UDP 伪装补上剩下的四种——端口跳跃（udphop）、DNS 隧道（xdns）、ICMP 隧道（xicmp）、打洞会合（realm）。
- udphop 只在客户端生效：生成服务端入站时自动去掉，服务端照常监听原端口。
- 已用 Xray 26.11.9 在本机跑通真实流量：xdns 用客户端直连服务端端口的方式（未经公共 DNS 和 NS 委派），realm 配合本机的 sing-box Hysteria Realm 服务与公共 STUN。

## 0.1.0-alpha.50

- `xm node schema`：补齐与 3x-ui 剩余的差异——Reality 的额外 Short ID 与额外 SNI，TLS 证书的 OCSP 装订、只加载一次、补全证书链，XHTTP 的 XMUX（客户端连接复用参数）。
- 入站扩展里新增三个由管理器处理的键：`realitySettings.extraShortIds`、`realitySettings.extraServerNames`（追加到生成的 Short ID / SNI 之后）、
  `tlsSettings.certOptions`（合并进证书条目）；它们不会以原名写进 Xray 配置。
- 已用 Xray 26.11.9 验证（配置校验加真实流量）。

## 0.1.0-alpha.49

- `xm node schema`：新增「FinalMask」分节（VLESS / VMess / Trojan / Shadowsocks），同一份设置写入服务端入站和客户端出站：
  - TCP 伪装（RAW、WebSocket、gRPC、HTTPUpgrade、XHTTP；TLS 或无安全层）：分片、Sudoku、自定义头部、Minecraft 伪装（xmc）、来源过滤。
  - UDP 伪装（mKCP、Hysteria 传输）：Salamander（含 Gecko 分片）、mKCP 旧式头部 / 种子、Sudoku、噪声、自定义头部、来源过滤。
  - Hysteria 传输的 QUIC 参数：拥塞控制、BBR 档位、Brutal 带宽、空闲超时、保活、并发流、接收窗口、路径 MTU 探测与 GSO 开关。
  - 字段类型新增 `blocks`（每项选一种类型，`variants` 给出该类型的字段）。xdns、xicmp、realm、udphop 需要额外的网络环境，仍用命令行 JSON 设置。
- 上一版与本版的表单选项已用 Xray 26.11.9 逐项验证（配置校验加真实流量）。Reality 与 TCP 分片同时使用时无法连通，表单在 Reality 下不提供 TCP 伪装。

## 0.1.0-alpha.48

- `xm node schema`：按 3x-ui「添加入站」补齐 VLESS / VMess / Trojan / Shadowsocks 的细项，全部是结构化字段，写入节点的 Xray 入站 / 出站扩展
  （顶层新增 `json_flags`、`ext_from`）：
  - 传输：RAW 的 HTTP 伪装（路径、Host）；mKCP 的 MTU、TTI、上下行容量、CWND 倍数、发送窗口；WebSocket 的心跳与请求头；HTTPUpgrade 请求头；
    gRPC 的 Authority 与 Multi Mode；XHTTP 的请求头、填充（含混淆模式）、会话 ID、序号、上行数据位置、上传大小与间隔、SSE / gRPC 头开关；
    VLESS 新增 Hysteria 传输（认证密码、UDP 空闲超时）。
  - TLS：最低 / 最高版本、加密套件、密钥交换曲线、拒绝未知 SNI、禁用系统根证书、会话恢复、ECH、证书指纹固定、按名称校验证书。
  - Reality：ML-DSA-65、Xver、SpiderX、最大时间差、客户端版本范围、回落限速、调试输出。
  - Sockopt（新分节）：mark、TCP 保活 / 最大分段 / 用户超时 / 窗口上限、拥塞控制、透明代理、多路径 TCP、Penetrate、仅 IPv6、信任的转发头。
  - 嗅探：仅用元数据、排除域名、排除 IP。回落改为多条（SNI、ALPN、路径、目标、Xver），取代原来的单个回落目标。
  - Shadowsocks 可选传输与 TLS。
- 新增 `--reality-mldsa65 true|false`（自动生成 ML-DSA-65 密钥）与 `--ech 域名|none`（自动生成 ECH 密钥，客户端配置写入出站扩展）。
- 表单描述新增字段类型 `pairs`（名称 → 值）、`rows`（多行表格，`columns`），以及 `join`、`from_match`。

## 0.1.0-alpha.47

- `xm node add vless` / `xm node set` 新增 `--vless-auth x25519|mlkem768|none`：自动生成配对的 VLESS Encryption 密钥并写入服务端
  decryption 与客户端 encryption，`none` 关闭；不能与 `--vless-encryption` / `--vless-decryption` 同时使用。
- `xm node schema`：VLESS 新增「VLESS 加密」（不启用 / X25519 / ML-KEM-768），网页面板添加和编辑节点时可直接选择，不需要填写密钥。
  字段新增 `from_match`（按正则把现有值换成选项值）。

## 0.1.0-alpha.46

- `xm node schema`：每个字段标明现有节点里对应的值在哪里（`from`）、创建后能否修改（`edit`、`create_only`），并给出修改命令（顶层 `edit`），
  网页面板据此用同一张表单编辑节点，只提交改动过的项。
- `xm panel schema` 新增页面：隧道（Cloudflare Tunnel、多域名路由、cloudflared 程序）、网站与端口（443 端口复用、与现有网站共用 443、
  Reality 伪装站、OpenList）；流量页新增流量分组，系统页新增健康检查阈值、备份与清理。状态值带中文说明（`map`），令牌类字段标记为 `secret`，
  节点下拉可按协议筛选（`source.filter`），节点列表可点选（`tags` + `source`）。去掉节点菜单里的简易「编辑」。

## 0.1.0-alpha.45

- `xm node schema` 升到 version 3：字段按 3x-ui「添加入站」的顺序和分节重排（启用、备注、协议、监听、端口、总流量、流量重置、到期时间，
  然后是客户端、协议设置、传输、安全、嗅探、高级）。新增字段类型 `radio`（按钮组）、`tags`（多选），以及 `random`、`generate`、`auto`、
  `value`、`suffix`、`invert`、`readonly`、`top` 和 `post`（节点创建后接着执行的命令，如流量额度、到期时间）。

## 0.1.0-alpha.44

- `xm node add` 新增 `--uuid`、`--password`、`--short-id`：指定首个用户的 UUID / 密码和 Reality Short ID（默认仍自动生成），
  便于沿用其他面板的凭据，也供网页面板在表单里显示和重新生成。Shadowsocks 2022、ShadowTLS、Snell 的密钥有固定格式，不能指定。

## 0.1.0-alpha.43

- `xm panel schema` 的「系统」页去掉「卸载」：卸载改由网页面板内置提供（在脚本页顶部和机器设置里），对任何版本的脚本都可用。

## 0.1.0-alpha.42

- `xm panel schema` 的「系统」页新增「卸载」：在网页面板里卸载本脚本及其管理的核心，可选择同时删除全部数据。

## 0.1.0-alpha.41

- 新增 `xm panel schema`（来源 `schemas/panel.json`）：描述网页面板的功能页——用户、流量、出站与分流、系统，
  以及节点的编辑、到期、复制、轮换——每页显示哪些状态和表格、有哪些操作、操作对应的命令和参数。
  面板据此生成界面，脚本的功能与网页保持一致；新增或修改命令时须同步更新该文件。

## 0.1.0-alpha.40

- 新增 `xm substore remote status --json`：输出是否已连接中心 Sub-Store、来源名、显示名、标签、上次推送时间和最近一次失败原因
  （不包含后端地址），供网页面板显示同步状态。

## 0.1.0-alpha.39

- 修复 `xm cert status` 在 jq 1.6 上报语法错误（`label` 是 jq 的保留字）。

## 0.1.0-alpha.38

- 证书的 DNS-01 验证新增三家服务商：阿里云、腾讯云 DNSPod、NameSilo（原有 Cloudflare 不变）。
  `xm cert setup <cloudflare|aliyun|dnspod|namesilo> --email EMAIL --stdin` 配置凭据，凭据从标准输入读取，不进入进程列表；
  `xm cert status` 以 JSON 输出当前服务商。签发、每日自动续期和部署到节点沿用原有流程。
  只有 Cloudflare 会自动创建节点域名的 A/AAAA 记录；其他三家只用于证书验证，域名解析需自行指向本机。
  NameSilo 的记录生效较慢，签发时会等待 15 分钟。

## 0.1.0-alpha.37

- `xm node schema` 不再包含任何 JSON 输入字段，也去掉了「专家」分组：面板的添加节点表单里不会出现需要手写 JSON 的地方。
  原始配置片段仍可通过命令行参数使用。

## 0.1.0-alpha.36

- `xm node schema` 升级为第 2 版：字段带分组（基础 / Reality / 传输 / TLS / 性能与混淆 / 高级 / 备注与标签 / 专家）、
  显示条件（例如选了 WebSocket 才出现路径和 Host）和更明确的选项文字，供面板生成类似 3x-ui 的分步表单。

## 0.1.0-alpha.35

- Debian/Ubuntu 安装依赖时只处理确实缺少的软件包：依赖已齐全时不再运行 `apt-get update`，
  软件源索引刷新失败时改用现有索引继续安装。此前任意一个第三方软件源异常或 apt 锁被占用，都会让安装和升级在第一步失败。

## 0.1.0-alpha.34

- 新增 `xm node schema`：以 JSON 输出 `xm node add` 支持的协议、每个协议的参数、输入类型和可选值
  （来源 `schemas/node-form.json`）。网页面板据此生成添加节点的表单，脚本新增参数后面板无需改动。
  新增或修改 `node add` 参数时须同步更新该文件。

## 0.1.0-alpha.33

- 添加/修改节点时，“客户端连接地址”改为选项：有域名时 1 域名（默认）、2 自动获取的本机公网 IP、3 手动输入；
  没有域名时 1 本机公网 IP（默认）、2 手动输入。

## 0.1.0-alpha.32

- 彻底卸载（`xm uninstall --purge` / 面板“删除程序及全部数据”）时，列出本脚本在 Cloudflare 创建的 A/AAAA 记录并询问是否一并删除。
  只按创建时打上的标记识别，手动创建或仅被复用的记录不会删除；Cloudflare 不可达时只提示，卸载继续。普通卸载不动 DNS。

## 0.1.0-alpha.31

- 服务器换公网 IP（域名不变）后的处理：
  - `xm settings refresh-ip` 与面板“核心通用设置 → 服务器换了 IP”：重新探测公网 IP，把使用旧 IP 的默认地址和节点连接地址
    换成新 IP，更新本机在 Cloudflare 上的 A/AAAA 记录，并刷新分享链接、订阅和中心 Sub-Store 来源；
  - 每 15 分钟的维护任务自动检查：两个独立服务报告相同的新 IPv4 时自动执行同样的更新；DNS 未更新成功会在后续检查中重试；
  - 只改“属于本机”的 DNS 记录：带本管理器标记的，或仍指向本机旧 IP 的；指向其他服务器、开启橙云的记录不动；
  - 申请证书/接入域名时，遇到仍指向本机旧 IP 的记录会自动改指，不再报“已有指向其他地址的记录”。
  证书按域名签发，换 IP 后继续有效，无需重新申请。
- 新增 `xm cert delete 域名` 与证书菜单“删除证书”：删除证书文件并停止续签；仍被节点或网站使用时拒绝并列出使用者。

## 0.1.0-alpha.30

- 移除核心回滚：`xm core rollback` 与面板中的回滚项。磁盘上只保留正在使用的 Xray 核心；升级成功后旧版本立即删除，升级失败时不留下未使用的版本。
  需要旧版时用 `xm core update 版本号`。升级时先用新核心校验配置、启动失败自动切回的保护不变。

## 0.1.0-alpha.29

- 不留垃圾：删除节点或用户时同时删除其导出的客户端文件（含凭据）；定期维护会清掉已不存在的节点/用户的导出目录。

## 0.1.0-alpha.28

- 性能：单节点分享的客户端文件（sing-box/Xray/mihomo 配置）按内容缓存。节点、凭据、共享设置或核心程序未变化时
  直接复用，不再重新生成；任一变化即失效。导出文件与终端输出和之前逐字节一致。

## 0.1.0-alpha.27

- 稳定性：排查全部“管道读端提前关闭”的写法（与 alpha 上一版 Sub-Store 菜单退出码 141 同类）。管道末端的
  `grep -q` 改为读完整个输入的 `pipe_has`，`head`/带 `exit` 的 awk 改为不提前退出的等价写法，避免 pipefail 下
  把“已匹配”误判为失败（例如 UFW 状态、端口占用、版本校验）或中止操作。
- 性能：分享链接按内容缓存（节点、凭据、公网入口设置任一变化即失效，带警告的结果不缓存）。`share all`、
  Sub-Store 链接导出、订阅刷新和中心 Sub-Store 推送在节点未变化时不再为每条链接重复运行约 30 次 jq；
  `share all` 不再把每条链接生成两遍。输出与之前逐字节一致。

## 0.1.0-alpha.26

- 修复：已接入中心 Sub-Store 时打开“Sub-Store 订阅管理”菜单直接中止（退出码 141）。菜单顶部的状态改用单行函数，
  不再经管道截取多行输出。
- 重新连接或更换中心 Sub-Store 时，来源名和显示名默认沿用当前值；提示改名会在中心新建来源。

## 0.1.0-alpha.25

- 移除故障诊断与修复：面板入口、`xm doctor`、`xm repair`、`xm probe` 及只为它们服务的检查函数。运行状态、
  运行日志、健康监控和操作时的配置校验与自动回滚不变。
- “VPS 与网站运维”从 10 项整理为 5 项：1 新 VPS 一键初始化（含组件状态）、2 防火墙与 SSH 防护、
  3 网站与 443 共用（REALITY 与本机网站 / 多节点 SNI 分流 / OpenList）、4 网络调优与测速、
  5 程序与缓存维护（Caddy、缓存与日志、支持的系统）。
- 彻底卸载改为 y/N 确认，不再要求输入 DELETE。
- 主菜单其后各项前移：10 运行日志、11 核心通用设置、12 VPS 与网站运维、13 节点流量与限速、14 通知与健康监控、
  15 卸载管理器、16 Sub-Store 订阅管理。

## 0.1.0-alpha.24

- 移除“完整客户端配置”：主菜单第 5 项、节点创建后“生成完整客户端配置”入口与 `xm export config`。每个节点的分享链接、
  二维码、客户端文件（主菜单 4）和动态订阅不受影响，`xm export outbounds` 保留。
- 主菜单去掉“节点与客户端 / 维护与扩展”分组标题，成为连续列表：5 TLS 域名证书、6 CF Tunnel、7 更新管理器与核心、
  8 Xray 出站、WARP 与分流、9 Xray 流量统计、10 运行日志、11 故障诊断与修复、12 核心通用设置、13 VPS 与网站运维、14 节点流量与限速、
  15 通知与健康监控、16 卸载管理器、17 Sub-Store 订阅管理。文档中的面板路径同步更新。

## 0.1.0-alpha.23

- 新增 `xm substore remote set|push|status|disable` 与面板 `18 → 13`：接入已有的中心 Sub-Store，与 sb-manager 相同。
  本机节点作为中心的一个本地来源推送；首次创建时设置显示名和标签，之后只更新节点内容；每次成功的修改后按指纹判断，
  有变化才在后台推送；中心不可达只记录并在状态中提示。
- 修复：Sub-Store 链接导出会为无法表达的节点写入空行。

## 0.1.0-alpha.22

- 移除节点模板与批量操作：面板“节点模板与批量操作”、`xm node template list|save|delete|add`、
  `xm node enable-all|disable-all`；状态中的 `node_templates` 自动删除。`xm node clone` 保留。
- 主菜单其后各项前移：17 卸载管理器、18 Sub-Store 订阅管理。

## 0.1.0-alpha.21

- 移除备份与恢复功能：`xm backup`、`xm restore`、面板“13. 备份与恢复”、Telegram `/backup` 与
  `xm notify bot backup on|off`（状态中的 `notifications.bot.backup` 自动删除）。操作失败时的自动回滚快照不受影响；
  `xm substore backup|restore` 仍可备份 Sub-Store 数据。
- 主菜单 13 之后的各项前移一位：13 核心通用设置、14 VPS 与网站运维、15 节点流量与限速、16 通知与健康监控、
  17 节点模板与批量操作、18 卸载管理器、19 Sub-Store 订阅管理；旧的 21 入口移除。
- 子菜单输入超出范围时提示“先输入 0 返回上一级”，避免把主菜单编号输在子菜单里。

## 0.1.0-alpha.20

- REALITY 与本机网站共用 443：
  - `xm reality setup` 的域名已是本机 Nginx/Caddy 的 HTTPS 网站时直接使用，不再强制安装 OpenList；
  - 添加 VLESS 节点时检测本机网站并推荐“借用本机网站伪装并共用 443”，Reality 菜单可直接选择本机网站；
  - 新增 `xm reality sites`、`sync`、`site add DOMAIN [--proxy 端口]`、`site remove DOMAIN`，共存后继续添加
    OpenList 或反代网站、接入手写的 443 网站；`xm openlist setup/detach` 在共存时自动走这条路径；
  - 所有网站域名都写入 Xray `serverNames`；
  - `detach` 改为按迁移标记还原 `listen`，保留共存期间添加或修改的网站（旧版本迁移的配置同样可还原）；
  - 重新接入同一网站时复用上次停用的节点，`detach` 不留下空目录。
- 修复：所有回滚都会误报“自动恢复未完成”。trap 中调用的函数里，裸 `return` 继承的是触发回滚的失败状态；
  现统一改为 `return $?`。
- 修复：xm 自己生成的备份无法恢复（`var/user-usage.json` 不在恢复白名单中）。

## 0.1.0-alpha.19

- `xm update` 的前置检查同样接受“链接丢失但核心已下载”的情况，让 alpha.17 及更早版本更新后丢失 `bin/xray` 的机器可以直接修复。

## 0.1.0-alpha.18

- 修复 `xm update` 失败（`--keep-core 需要已有 Xray 核心`）：更新脚本时连同 `bin/xray` 链接一起删除。现在保留 `bin/`，
  链接已丢失时自动指向已下载的最新核心。

## 0.1.0-alpha.17

- 修复 Xray 服务启动失败（`203/EXEC Permission denied`）：`/usr/local/lib/xray-manager/bin` 在 `umask 027` 下被创建为 0750，
  非 root 的服务用户无法进入。现以 0755 创建，权限修复也覆盖该目录，已安装的机器下次操作时自动修正。
- 添加/修改 VLESS 节点时，监听地址改为带说明的选项（公网 IPv4+IPv6、仅 IPv4、仅本机、指定网卡 IP）。
- 客户端 TLS 指纹改为选项：chrome、firefox、safari、ios、android、edge、360、qq、random、randomized、randomizednoalpn，或手动输入。

## 0.1.0-alpha.16

- xray-manager 只使用 Xray：移除 sing-box 内置 TCP/SNI 复用后端（只保留 nginx/caddy/nginx-site，旧状态自动改为 nginx）、
  对 sing-box 进程的端口识别、`xm api`/`xm realm`/`settings dns` 的专用提示、安装与卸载中的 sing-box 服务名、
  Alpine 依赖中的 gcompat（Xray 与 cloudflared 均为静态程序）；导出 sing-box 客户端配置时不再调用本机 sing-box 检查。
  sing-box 仍作为客户端格式之一保留在分享与订阅中。

## 0.1.0-alpha.15

- 性能：状态内容与版本都未变化时跳过启动时的迁移、校验与凭据检查（`/run/xray-manager/.state-ready`），只读命令与面板每页更快；
  状态页并行探测 UFW/Fail2ban，资源指标每页只算一次。改坏的状态仍会被完整检查。

## 0.1.0-alpha.14

- 不留垃圾：状态迁移失败时不再在 `/etc/xray-manager` 留下空的 `.state-normalize.*`；拿到管理锁时清理配置与密钥目录中过期的点开头临时文件。

## 0.1.0-alpha.13

- 性能：状态结构校验与 8 个模块校验并行运行，按原顺序报告第一个错误（失败项在前台重跑以保留原有提示）。

## 0.1.0-alpha.12

- 性能：同一份状态内容在一次命令里只完整校验一次（原来一次操作会重复校验最多三次）；分享页三种客户端格式在显示链接时并行生成
  （4.2 → 2.5 秒）；状态页与健康检查对 UFW/Fail2ban 只探测一次（1.7 → 1.4 秒）。输出不变。

## 0.1.0-alpha.11

- 出站订阅（3x-ui 对齐）：`xm xray outbound sub add NAME URL [--balancer leastPing|…|none]` 把远程订阅（链接列表或 base64）
  导入为出站 `NAME-1…N` 并建同名负载均衡；每日任务自动刷新，失败保留原节点；订阅地址存于 0600 密钥文件。
  新增 `libexec/share_to_xray.jq`：vless/vmess/trojan/ss/hysteria2/socks/http 链接转 Xray 出站，拒绝 allowInsecure，
  已用 xm 自身全部协议的分享链接往返实测。面板分流菜单 13。
- 修复：路由测试在使用 leastPing/leastLoad 负载均衡时无法启动；结果中注明所属负载均衡。

## 0.1.0-alpha.10

- Telegram 机器人（3x-ui 对齐）：`/online`；`/backup` 把完整备份发到管理员会话（含凭据，需 `xm notify bot backup on` 开启）。
- `xm user tg NODE USER TG_ID`：绑定后该用户私聊机器人可用 `/me`（用量、到期）与 `/link`（分享链接），只能看到自己的数据。
- 到期前 3 天、流量达 80% 时各提醒一次（管理员通知渠道；已绑定的用户也会收到），按周期去重。

## 0.1.0-alpha.9

- `xm node clone SRC NEW`：复制节点全部设置（含传输、REALITY 目标、QUIC 参数），自动选端口并重新生成全部凭据。
- 修复：节点模板此前会传入已移除的 sing-box 参数而失败，且不保存 Xray 传输设置；现在保存 `xray.inbound`
  （剔除私钥、用户等机密）并支持全部协议。
- `xm user set-usage`（修改本周期已用流量）、`xm user export|import`（同协议节点间迁移用户，凭据不变）；面板用户菜单 17–19。

## 0.1.0-alpha.8

- `xm xray dns set SERVERS [--strategy UseIP|UseIPv4|UseIPv6] [--fakedns]|clear`：Xray 内置 DNS 与 FakeDNS。
- `xm xray route strategy AsIs|IPIfNonMatch|IPOnDemand`：路由域名策略。
- 访问日志默认关闭（此前 Xray 会把每条连接写入日志）；`xm xray log access on|off`，`xm logs access` 查看。
- 面板：Xray 菜单 10。

## 0.1.0-alpha.7

- 订阅（3x-ui 对齐）：不带 `?format` 时按 User-Agent 自动选择——Clash/mihomo/Stash/FlClash → mihomo，
  sing-box/SFA/Hiddify → sing-box，v2rayN/v2rayNG/Shadowrocket/Happ/NekoBox 等 → base64 链接；新增 `format=base64`；
  返回 `Profile-Title`、`Profile-Update-Interval`。用户停用/到期/流量用尽时返回说明原因的占位节点。
- `xm subscription remark set '{name} | 剩余 {remaining} | {days}天'`：用户订阅链接的节点名模板（面板订阅菜单 4）。

## 0.1.0-alpha.6

- `xm xray outbound test [TAG]`：为每个出站临时启动本机 Xray 测连通与延迟，支持链式出站，不影响运行中的服务。
- `xm xray route test DOMAIN|IP[:PORT]`：用当前规则（含 geosite、负载均衡）判断目标会走哪个出口，出站全部替换为黑洞，不发出流量。
- `xm tools`：用当前 Xray 生成 UUID/X25519/WireGuard/ML-KEM-768/ML-DSA-65/VLESS 加密/ECH；`reality-check` 检查 TLS 1.3、
  X25519MLKEM768 与证书覆盖；`cert-hash` 计算证书 SHA-256。自定义 REALITY 目标时面板自动检查并提示。
- 面板：Xray 菜单 8/9、分流菜单 11/12。

## 0.1.0-alpha.5

- 用户（3x-ui 对齐）：`xm user add NODE --count N` 在一个事务里批量添加并可同时设配额/天数/在线 IP；
  `--expire-after-first-use N` 首次产生流量后才开始计时；`--reset-period day|week|month` 按日/周/月重置流量；
  `xm user online` 查看在线用户与 IP；`xm user purge-depleted` 删除流量耗尽或已到期的用户。面板用户菜单 12–16。

## 0.1.0-alpha.4

- 新增 `xm xray geo status|update|remove`（面板 9 → 10）：按需下载 Loyalsoldier geoip/geosite（约 28 MiB），
  按 GitHub 发布摘要校验，新文件先通过 Xray 配置检查再替换，失败恢复；已安装时每日任务每 7 天刷新。
  分流规则支持 `geosite:`、`geoip:`（如 `geoip:private`），实测拦截生效。
- 分享页统一：先显示链接与二维码，Xray / mihomo / sing-box 配置各自独立导出，某种格式无法表达时只跳过该格式；
  MASQUE 显示 Xray 配置文件。
- 修复：诊断与健康检查只检测 TCP，UDP 节点（Hysteria2、WireGuard、MASQUE、UDP 转发）被误报未监听。
- 清理：sing-box 专属参数统一给出“请使用 sb-manager”的提示；删除 Snell/ShadowTLS 分享路径。
- 文档：3XUI_PARITY 新增面板级功能对照表。

## 0.1.0-alpha.3

- 状态精简：读取时移除 sb-manager 遗留的 sing-box 字段（`api`、`realm`、DNS 设置、`core_channel`、
  Hysteria2 Realm/Gecko/BBR/Chrome 选项）；分享链接与模板只保留 Xray 支持的参数，输出不变。
- 修复：Sub-Store 安装函数的默认端口仍为 sb-manager 的 3001，与共存的 sb 冲突；改为 3002。
- 文档：重写 ARCHITECTURE、STATE_SCHEMA，OPERATIONAL_FEATURES 去除 sing-box/Snell 内容。

## 0.1.0-alpha.2

- 3x-ui 参数：`--udp-idle-timeout`、`--quic-congestion/--quic-idle-timeout/--quic-keepalive`（Hysteria2）、
  `--allow-transparent`（HTTP）、`--port-map`（Tunnel）；Xray 客户端导出新增 Hysteria2 与 SOCKS/HTTP/mixed。
- 修复：已有 Hysteria2 节点后启用 Salamander 时生成混淆密码（之前为空，`xray -test` 不报错但运行时监听失败）；
  `node set --method` 支持 AEAD；VLESS/Trojan REALITY 未给握手目标时默认使用 SNI 站点，客户端地址用公网 IP。
- 面板：VLESS 向导首项为“推荐 REALITY + Vision”，只需选端口；向导步骤回车即取推荐值。
- 性能（23 节点）：添加节点 22.6→5.0 秒；渲染按内容缓存 3.1→0.36 秒；状态校验 2.9→0.76 秒；
  流量页 5.6→0.7 秒；节点选择 2.6→0.45 秒；面板 20 个页面均在 0.8 秒内打开（完整状态页 1.6 秒）。

## 0.1.0-alpha.1

- 只使用 Xray-core：单核心候选配置 → 校验 → 原子安装 → 回滚；命令 `xm`，配置 `/etc/xray-manager`，
  服务 `xm-*`，可与 sb-manager 共存。
- 协议：VLESS、VMess（任意传输/TLS，及 WS + CF Tunnel 模板）、Trojan（任意传输，TLS/REALITY）、
  Shadowsocks（2022 与 AEAD，可叠加传输/TLS）、Hysteria2、WireGuard、MASQUE、Tunnel、
  SOCKS/HTTP/mixed。均用 Xray、mihomo 客户端以真实流量验证。
- 客户端导出：分享链接、Xray、mihomo、sing-box、wg-quick；无法表达的字段拒绝导出并说明原因。
- 用户级流量配额、重置日、到期与在线 IP 上限覆盖全部多用户协议。
- 面板向导新增 VMess/Trojan/SS 传输选择、WireGuard、Tunnel、MASQUE；标题栏、更新、诊断菜单改为 Xray。
- 性能：`node list`、`status`、健康检查和面板标题改为单次 jq 处理（19 个节点：4.0→0.5 秒、8.7→1.6 秒、
  标题 0.43→0.05 秒）；状态页同时检测 UDP 监听。
- 拿到管理锁时清理中断操作遗留的临时文件；移除 sing-box 渲染器、无用函数与 sing-box 专属文档。
