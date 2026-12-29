# 从部署到日常使用

这份手册区分三个操作者：电脑主人、本地 Codex 和云端 Muse。所有路径、origin 和会话名均为占位示例，不包含个人部署信息。

**如果原部署已经能查，代码同步完成后无需重新安装、注册账号或重新录入 token。** 当前运行目录与仓库工作副本可以暂时分开。只有需要把运行位置迁入本仓库时，才执行后文的迁移步骤。

## 谁做什么

| 操作者 | 负责内容 | 完成标志 |
| --- | --- | --- |
| 电脑主人 | 账号登录、授权两台设备加入同一 tailnet、在安全框中填 token、保持电脑可用 | Windows 与 Muse 能互访，凭据已配置 |
| 本地 Codex | 查已有读取器、配置和启动桥、启用 Serve、验证本机接口、维护快照 | HTTPS 地址、接口文档、实测结果已交付 |
| Muse | 加入网络、请求安全凭证配置、按文档查询、做云端验收 | 状态、会话、群聊、搜索、日期查询实际通过 |

不需要在云端安装微信，也不需要把整份数据库复制到云端。Muse 按需请求本机接口。

## 先填部署参数

这些信息只在本人受保护的本机记录中保存，不要把实际值提交到公开仓库。

| 参数 | 示例或含义 |
| --- | --- |
| `<REPO_DIR>` | `C:\src\wechat-ilink-watchdog` |
| `<MODULE_DIR>` | `<REPO_DIR>\bridges\wechat-history` |
| `<VIEWER_DIR>` | 已能读取微信记录的原项目目录 |
| `<STATE_DIR>` | 默认 `%LOCALAPPDATA%\WeChatMuseBridge`，位于仓库外 |
| `<HISTORY_ORIGIN>` | Serve 返回的 `https://主机名.tailnet.ts.net`，不带接口路径 |
| `<OLD_CODE_DIR>` | 迁移前正在运行的桥代码目录；首次部署没有此项 |

token 不填在这张表、prompt 或聊天里。它只保存在状态目录和 Muse 的安全凭证配置中。

## 本地电脑：首次部署

### 1. 获取代码，确认已有读取器

```powershell
git clone https://github.com/Rainyrou/wechat-ilink-watchdog.git C:\src\wechat-ilink-watchdog
Set-Location C:\src\wechat-ilink-watchdog\bridges\wechat-history
node --version
python --version
```

本地 Codex 应核对：Node 至少 24，Python 环境含归档构建器的依赖，原读取器的接口与 [README](README.md) 一致，已有归档和凭据可用。读取器不是本仓库的一部分；缺依赖时先报告具体缺项，避免把整个旧项目的 private 目录复制进 Git。

可把 [本地部署 prompt](prompts/local-codex-setup.md) 交给本地 Codex，让它完成这一段。

### 2. 登录 Tailscale

Windows 安装并登录 Tailscale。首次没有账号时，由主人完成账号创建；若 Muse 已在一个 tailnet 中，加入同一网络即可，不再创建另一套网络。

```powershell
& 'C:\Program Files\Tailscale\tailscale.exe' status
& 'C:\Program Files\Tailscale\tailscale.exe' ip -4
```

应显示已连接，并分配 Tailscale 地址。登录和授权由主人完成；不要把 Tailscale 登录凭据贴给 Agent。

### 3. 初始化私有状态目录

在本模块目录设置真实读取器路径。后续新终端也需设置相同变量，或使用本机自己的启动包装脚本保存非秘密路径。

```powershell
$env:WECHAT_VIEWER_PROJECT = 'C:\path\to\wechat-viewer'
# 只有需要自定义时设置；否则使用默认状态目录。
# $env:WECHAT_MUSE_STATE_DIR = 'C:\path\to\private-bridge-state'
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
& $ps -NoProfile -ExecutionPolicy Bypass -File .\initialize.ps1
```

初始化脚本只允许专用目录，不允许把仓库根目录、用户主目录、读取器目录等作为状态目录。状态内会包含明文派生副本和 token，应保留其受保护权限。

### 4. 准备快照并启动

```powershell
node .\prepare.cjs
& $ps -NoProfile -ExecutionPolicy Bypass -File .\start.ps1
```

已有可用 `archive.db` 时可以跳过准备。准备过程可能耗时几分钟；输出应只有阶段、文件数量和消息条数，不应输出正文或凭据。

启动会创建随机 token，并返回本机 URL。用原归档中的真实账号 ID 识别自己发出的消息，避免账号目录后缀导致所有 `self` 标记为 false。

### 5. 配置 HTTPS

```powershell
& 'C:\Program Files\Tailscale\tailscale.exe' serve --bg --https=443 http://127.0.0.1:18766
& 'C:\Program Files\Tailscale\tailscale.exe' serve status
```

首次可能返回开通网页，主人在网页启用 Serve/HTTPS。记录命令实际返回的 HTTPS origin，不猜测主机名。不使用 Funnel，不开放路由器端口。

Windows 控制台如明确提示需要管理员权限，由主人在管理员终端重试同一条命令。不要为了解决权限问题把服务改为通配地址监听。

### 6. 本机验收

```powershell
npm test
python -I -B .\verify.py --base 'https://YOUR-PC.YOUR-TAILNET.ts.net'
```

测试会实测无 token 的 401、文档读取、错误参数提示、会话列表、群聊 20 条、关键词和日期范围，并验证正常 CA/主机名证书。不要使用跳过证书验证的选项。

测试数据需含至少 20 条群消息，且默认关键词“今天”有命中；否则换成一个已知关键词：

```powershell
python -I -B .\verify.py --base 'https://YOUR-PC.YOUR-TAILNET.ts.net' --keyword '已知关键词'
```

报告位于状态目录的 `verification-https.json`。它不是云端验证结果，不能把本机访问 Tailscale 地址写成“另一台设备已通过”。

## Muse：网络、凭据和云端验收

### 1. 加入同一网络

若 Muse 已有 Tailscale 连接器，使用它的网络加入流程即可，不必另装系统客户端。若它直接管理 Linux 主机，按 [官方 Linux 安装说明](https://tailscale.com/docs/install/linux) 安装后运行：

```bash
sudo tailscale up
```

让 Muse 返回授权链接，主人用与 Windows 相同的账号完成授权。再让它确认能访问 Windows 节点。可以使用 [Muse 接入 prompt](prompts/muse-connect-and-test.md)。

### 2. 先测不带 token

让 Muse 请求 `<HISTORY_ORIGIN>/bridge/status`，不带凭据应得到 401。这证明网络与 HTTPS 路径能到达网关；此时 401 是预期结果。

如果 Muse 的安全连接器要求可信 HTTPS + MagicDNS origin，就使用 Serve 地址，不能用纯 HTTP IP 地址替代。已保存的凭据可能按 origin 绑定，更换域名或端口后需检查绑定。

### 3. 主人安全录入 token

让 Muse 对该 origin 发起安全凭据录入，格式是 `Authorization: Bearer <TOKEN>`。本机运行：

```powershell
& $ps -NoProfile -ExecutionPolicy Bypass -File .\copy-token.ps1
```

把剪贴板内容粘到 Muse 的安全凭证字段，不粘到聊天正文。脚本不会打印值。若连接器字段需要完整 Header 值，则填写 `Bearer ` 加 token；若它已选择 Bearer 类型，只填写 token，避免重复前缀。

token 在同一个状态目录中保持不变；正常重启、代码更新和迁移不需要重录。

### 4. 按接口文档实测

Muse 使用已注入凭证请求 `/bridge/docs`，然后完成：

| 测试 | 预期 |
| --- | --- |
| `/bridge/status` | 200，`ready: true` |
| `/api/status` | 200，可读取 `snapshotAt` 与限制 |
| `/api/conversations?limit=1000` | 200，包含 `items,total` |
| 选一个 `isGroup` 且 `count >= 20` 的会话 | 取其真实 `id`，不使用名字替代 |
| `/api/messages?conversation=<URL编码id>&limit=20` | 200，返回 20 条 |
| `/api/search?q=<编码关键词>&limit=20` | 200，并存在真实命中 |
| `/api/messages` 带 `conversation,from,to` | 200，记录落在指定日期范围 |

群 ID 的 `@chatroom` 不能删；参数名就是 `conversation`。列表默认返回 100 项只是分页，`total` 才是总数。

Muse 向主人报告状态码、返回条数、快照时间和未完成项目。验收不需要把消息正文、联系人或群 ID 发回本地 Codex。

### 5. 独立的最后确认

主人正常使用微信，人工确认收发不受影响；Agent 不代发测试消息。本地 Codex 可核对监听仅在 loopback/Tailscale、Serve 未启用 Funnel。若要满足公网不可访问验收，从真正不在 tailnet 的网络发起无凭据连接测试并记录结果；没有条件测试时写“未测”，不能靠代码推断为已通过。

## 日常使用

### 设置登录自启动

首次部署成功后可执行：

```powershell
& $ps -NoProfile -ExecutionPolicy Bypass -File .\enable-autostart.ps1
```

当前运行代码还在另一个目录时，使用 `-BridgeDirectory 'C:\path\to\existing-bridge'`。这会保存 reader/state/Node 的非秘密路径到状态目录的 `autostart.local.json`，在当前用户 Startup 文件夹放入启动项，并创建桌面 `Start WeChat History Bridge` 快捷方式。启动时隐藏运行、短暂重试并检查本机鉴权接口，不把 token 放入快捷方式或参数。

自启动生效条件是开机后进入当前 Windows 用户的桌面。无需重启 Codex、浏览器或重新安全录入 Muse 凭据。没有配置登录前运行的系统服务，也不会自动获取 Windows 登录密码。

若本地 Agent 的自动执行权限不允许创建启动项，由主人在 PowerShell 运行上面的安装命令一次。只有启动项实际创建、指向的脚本和配置均正确时才能说已启用；安装脚本写好或语法检查通过不等于已生效。不要自动重启电脑做验证，分别记录启动入口测试和实际整机重启测试的结果。

### 电脑重启后

1. 确认 Tailscale 已连接；不需要重新注册。
2. 已启用登录启动项时，进入桌面后等待桥自动启动；未启用则在本地终端设置原 reader/state 环境变量，执行 `start.ps1`。
3. 如需手动恢复，双击桌面 `Start WeChat History Bridge`；没有该快捷方式时使用 `start.ps1`。
4. 用 `serve status` 确认 HTTPS 映射仍在；缺失时重设同一条 Serve 命令。
5. 让 Muse 请求 `/bridge/status`。token 未变化时无需重新安全录入。

电脑关机、休眠或断网时 Muse 无法查询本机历史，但不影响 Muse 本身的其他云端功能。插电持续查询需要将插电自动睡眠设为“从不”；熄屏可保留，合盖和电池供电的行为取决于各自电源设置。不要在未得到主人同意时改动电源偏好。

仅关闭浏览器或 Codex 对话不会主动停止后台 Node 进程。登录启动项负责登录恢复和有限启动重试，不是持续崩溃监控或全天在线保证。Tailscale 设备认证过期时仍需按提示重新授权。

### 查找与总结

使用 [日常查询 prompt](prompts/muse-daily-query.md)。Muse 应先检查快照时间、定位会话，再查日期或关键词，重要结论读取上下文。不能把“当前归档内能查”说成“手机与账号从未丢失的全部历史都在”。

### 更新快照

当前 `autoSync` 为 false，微信的新消息不会自动进入查询快照。需要新记录时，先让本地 Codex 使用 [维护 prompt](prompts/local-codex-maintenance.md) 更新。

```powershell
& $ps -NoProfile -ExecutionPolicy Bypass -File .\refresh.ps1
```

它会停本桥、使用已有凭据更新副本、重建归档并尝试重新启动。刷新辅助脚本尚未在真实部署中整体运行验证；首次使用应由本地 Codex 观察退出码、确认旧归档在失败时保留，并重新实测查询。不要在两份代码目录同时刷新同一状态目录。

凭据失效时报告原读取器需要恢复可用状态；本桥不自动寻找新凭据。刷新成功后 Muse 检查新的 `snapshotAt` 再总结“今天”的记录。

## 从原代码目录迁移到本仓库

不必为了代码归档立即迁移运行实例。迁移时安排一个可接受的短暂停机窗口：

1. 记录原 reader 目录、状态目录与 Serve 配置，不复制 token 到文档。
2. 在旧目录执行旧的 `stop.ps1`，确认旧桥进程已停。
3. 在仓库模块目录设置相同环境变量。特别是自定义状态目录时必须保持一致。
4. 状态目录已有 `archive.db` 与 `token.secret`，直接运行新的 `start.ps1`，不重建快照、不重生成 token。
5. 执行本机 HTTPS 验证，并让 Muse 再测状态和一组查询。
6. 若已启用登录自启动，在新目录重新运行 `enable-autostart.ps1`，更新启动项绑定的代码路径。
7. 验证完成后再停用旧目录的启动入口。不要把外部读取器当成旧桥代码删除。

回退时停止新目录实例，再用旧目录启动，沿用相同状态和 token。本次桥没有注册 Windows 服务或开机任务，回退不需要删除系统任务。

后续更新代码使用 `git pull --ff-only`；有本地修改或冲突时先处理，不用强制重置覆盖文件。更新后重新运行测试，再按上述方式重启。

## 故障定位

| 现象 | 检查和处理 |
| --- | --- |
| 不带 token 返回 401 | 正常，继续配置安全凭证 |
| 带凭据仍 401 | 检查 origin 绑定、Header 是否含一次 `Bearer `、是否使用同一状态目录的 token |
| Muse 拒绝 HTTP + IP 注入凭据 | 使用 Serve 的可信 HTTPS + MagicDNS 地址 |
| 域名无法访问/连接超时 | 检查电脑是否休眠、两端 Tailscale、Serve 配置和桥进程 |
| 502 | Serve/网关可达，但上游桥不可用；检查本机日志与端口占用 |
| 400 `missing_conversation` | 参数应为 `conversation`，值取 `items[].id` |
| 消息接口 404 | 值可能是名字、截断 ID 或不在当前归档内；重新列会话并原样 URL 编码 |
| 列表只有 100 项 | 默认分页，使用 `limit/offset` 并看 `total` |
| 没有新消息 | 当前为快照，执行本地刷新并核对 `snapshotAt` |
| `self` 全为 false | 核对原归档真实账号 ID，不能直接用微信目录名 |
| 媒体/备份相关接口 503 | 此部署只启动归档查询实例，相应配套服务未启动 |
| 换目录后端口占用 | 先用原目录停旧桥；不要结束其他用途的 Node 进程 |

日志位于状态目录，不应提交到 Git。给 Agent 看错误时提供错误类型或已脱敏片段，不上传整份数据库、凭据或含正文日志。

## 停止与卸载

临时停桥：运行本目录的 `stop.ps1`。需要关闭网络映射时：

```powershell
& 'C:\Program Files\Tailscale\tailscale.exe' serve --https=443 off
```

彻底停用：若启用了登录启动项，先运行 `disable-autostart.ps1 -RemoveDesktopShortcut`，再停止桥、关闭本映射、在 Muse 撤销该服务凭据；确认不再需要后手动移除桥代码和专用状态目录。保留原读取器与微信源数据。如果 Tailscale 还有其他用途，不必卸载整个客户端；否则可在 Windows 应用设置中卸载。

## 给后来接手的 Agent

先读本手册、`README.md` 和 `MUSE-READ.md`。先确认当前运行代码目录及状态目录，再执行维护。不要因为 Git 中没有个人地址或 token 就重新创建它们；它们本来就保存在本机和安全凭证系统中。
