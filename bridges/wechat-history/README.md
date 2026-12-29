# 本地微信聊天记录桥

在 Windows 电脑上复用已有微信归档工具，为 Muse 提供带 token 的历史查询，通过 Tailscale Serve 提供私网 HTTPS。支持私聊、群聊、最近消息、关键词、日期范围和上下文。

这是接入层，与仓库根目录的 Linux iLink watchdog 独立部署。微信读取器作为外部本机依赖，不随本仓库分发。

- **完整流程与分工**：[RUNBOOK.md](RUNBOOK.md)
- **给 Muse 的接口说明**：[MUSE-READ.md](MUSE-READ.md)，部署后也可请求 `/bridge/docs`
- **可复制的提示词**：[prompts/](prompts/)

## 文件

| 文件 | 用途 |
| --- | --- |
| `bridge.cjs` | Bearer 鉴权、固定上游代理、Tailscale 监听与接口说明 |
| `gateway.test.cjs` | 使用合成数据测试鉴权、转发和参数提示 |
| `initialize.ps1` | 创建仅当前 Windows 用户和 SYSTEM 可读写的状态目录 |
| `start.ps1` / `stop.ps1` | 隐藏启动、停止本代码目录的桥进程 |
| `enable-autostart.ps1` / `disable-autostart.ps1` | 为当前 Windows 用户启用或关闭登录自启动 |
| `autostart.ps1` | 从私有配置恢复启动环境，失败短暂重试，并核对鉴权健康状态 |
| `prepare.cjs` / `build-local.py` | 调用已有读取器准备或重建本桥快照 |
| `refresh.ps1` | 停止本桥、更新快照、重新启动 |
| `copy-token.ps1` | 将 token 复制到剪贴板，不打印值 |
| `verify.py` | 实测查询，只记录状态、条数与验证范围 |

## 依赖与配置

需要 Windows、Node.js 24 或以上、Python 3.12、已登录的 Tailscale，以及已能读取数据库的本机 `wechat-viewer` 项目。Python 环境需已有构建器依赖，包括 `zstandard`。

当前读取器适配合同：

- `server.cjs` 导出 `createArchiveServer(archivePath, options)`。
- `decrypt.cjs` 导出 `decryptChangedSet(config, privateDir)`，仅使用原工具已有凭据。
- `build-archive.py` 导出 `build(root, output, account)`。
- 原项目的 `private/keys.local.json` 含已有读取凭据；原归档 `private/archive.db` 的 metadata 含真实 `account`。

不匹配的读取器需要适配，不能仅凭同名目录认定兼容。本桥不获取新凭据，也不调用进程凭据提取辅助脚本。账号标识取自原归档，不把带随机后缀的微信目录名当成账号 ID。

```powershell
$env:WECHAT_VIEWER_PROJECT = 'C:\path\to\wechat-viewer'
# 可选；默认是仓库外的 %LOCALAPPDATA%\WeChatMuseBridge。
# $env:WECHAT_MUSE_STATE_DIR = 'C:\path\to\private-bridge-state'
```

启动、准备、刷新、复制凭证和验证须使用一致配置。不设 reader 路径时兼容 `%USERPROFILE%\Desktop\git-clone\wechat-viewer`；推荐显式设置。

## 快速开始

在本目录的 PowerShell 运行：

```powershell
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
& $ps -NoProfile -ExecutionPolicy Bypass -File .\initialize.ps1
node .\prepare.cjs
& $ps -NoProfile -ExecutionPolicy Bypass -File .\start.ps1
& 'C:\Program Files\Tailscale\tailscale.exe' serve --bg --https=443 http://127.0.0.1:18766
```

已有可用 `archive.db` 的电脑不必重新准备快照。若从其他代码目录迁移，先用旧目录的 `stop.ps1` 停旧实例；详见操作手册。

首次 Serve 可能需要主人在 Tailscale 网页启用 HTTPS。使用命令返回的 MagicDNS HTTPS origin；Muse 需加入同一网络。将 token 填入 Muse 对该 origin 的安全凭证字段，注入 `Authorization: Bearer <TOKEN>`，不要把值写入聊天或文档。

## 运行方式

Tailscale Serve HTTPS → `127.0.0.1:18766` token 网关 → `127.0.0.1:18765` 归档查询后端。网关还监听本机 Tailscale 接口的 IPv4，不监听通配地址。使用 Serve，不启用 Funnel。

所有路径含状态和文档均要求 token。token 随机生成 48 字节，保存在仓库外状态目录的 `token.secret`。日志不记录消息正文、关键词、Authorization 或完整请求 URL。

网关透传后端路径与方法；后端是原项目的查询实例，未启动媒体识别、备份恢复等配套服务，对应接口可能返回 503。

## 验证

```powershell
npm test
python -I -B .\verify.py --base 'https://YOUR-PC.YOUR-TAILNET.ts.net'
```

验证脚本需要一份含至少 20 条群聊消息的快照，默认搜索“今天”；可用 `--keyword` 指定已知会命中的关键词。报告保存在状态目录，不含消息、联系人、群 ID 或 token。

脚本只证明运行它的机器发起请求成功，不自动宣称远端通过。Muse 验收流程见操作手册。公开仓库不保存个人部署的地址、数量、截图或验证报告。

## 启停与限制

`start.ps1` 启动，`stop.ps1` 停止。电脑需开机且不休眠。可选的 `enable-autostart.ps1` 会创建当前用户的登录启动项和桌面恢复快捷方式；默认不注册 Windows 服务或自动同步任务。

```powershell
& $ps -NoProfile -ExecutionPolicy Bypass -File .\enable-autostart.ps1
```

若当前可用的桥还在原代码目录，可加 `-BridgeDirectory 'C:\path\to\existing-bridge'`，不必立即迁移。下次登录 Windows 后自动启动；锁屏前尚未登录、电脑关机或休眠期间不能查询。桌面 `Start WeChat History Bridge` 用于手动恢复，不需要重录 token。关闭自启动使用 `disable-autostart.ps1`，加 `-RemoveDesktopShortcut` 同时移除桌面入口。

当前查询的是明文 SQLite 快照，覆盖本机保存且已有凭据可读取的记录，不代表手机未同步或已丢失的历史。源库之间不是同一原子事务快照；非文本消息主要显示类型和已有文字。

`refresh.ps1` 使用已有凭据更新副本并重建归档，期间服务暂不可用。失败保留上一份归档，不获取新凭据。后续刷新辅助脚本尚未在真实部署中整体运行验证；首次构建和查询链路已经实测。

彻底关闭先运行 `stop.ps1`，再执行：

```powershell
& 'C:\Program Files\Tailscale\tailscale.exe' serve --https=443 off
```

如需退出网络再执行 `tailscale down`。如果启用了登录启动项，卸载前先执行 `disable-autostart.ps1 -RemoveDesktopShortcut`。本桥没有防火墙放行规则；停止后可手动移除本模块与专用状态目录，保留原读取器与微信源数据。完整迁移和卸载流程见操作手册。

## 参考

[TraceMemo Reader Skill](https://github.com/Wxw-Gu/TraceMemo/blob/main/docs/agent/reader-skill.md)、[TraceMemo API](https://github.com/Wxw-Gu/TraceMemo/blob/main/docs/agent/api.md)、[WeFlow 社区 API 文档](https://github.com/hopol/WeFlow/blob/main/docs/HTTP-API.md)、[weflow-mcp](https://github.com/L-Chris/weflow-mcp) 与 [Tailscale Serve](https://tailscale.com/docs/features/tailscale-serve)。这些第三方项目未被打包进本仓库。
