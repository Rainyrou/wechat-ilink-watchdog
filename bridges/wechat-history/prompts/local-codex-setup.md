# 给本地 Codex：部署或核对

复制下面文字，替换路径占位符；不知道读取器位置时可以保留“请先定位已有工具”。

```text
请在这台 Windows 电脑上部署或核对本地微信历史记录桥。

仓库：https://github.com/Rainyrou/wechat-ilink-watchdog
模块：bridges/wechat-history
本机仓库目录：<REPO_DIR>
已有微信读取器目录：<VIEWER_DIR，或请先定位已有工具>
状态目录：<STATE_DIR，默认 %LOCALAPPDATA%\WeChatMuseBridge>

先读模块 README.md、RUNBOOK.md 和 MUSE-READ.md。先确认是否已有运行实例、它的代码目录、状态目录、Tailscale HTTPS 地址和 token 文件，已有可用部署就复用，不要重新注册账号或重生成 token。

核对 Node.js、Python、Tailscale，以及读取器导出的 createArchiveServer、decryptChangedSet 和 build 接口。只使用现有已授权凭据或已提供的明文归档；依赖不匹配或已有凭据不可用时报告具体缺项，不尝试获取新凭据。

若需要首次部署，配置 WECHAT_VIEWER_PROJECT 和可选 WECHAT_MUSE_STATE_DIR，初始化仓库外的私有状态目录、准备快照、启动桥、配置 Tailscale Serve 私网 HTTPS。Muse 不需要在云端安装微信。网页登录或网络授权需要我操作时，给出明确页面与操作步骤。

账号 ID 使用原归档 metadata 中的真实 account，不直接使用带后缀的微信目录名。只把代码和通用说明放进仓库，token、原读取器 private 目录、聊天数据库、日志和本机验证报告留在电脑上。

执行 npm test，并经实际 HTTPS 地址运行 verify.py。报告每项状态、条数、snapshotAt 和未测项目；不要输出正文、联系人或 token。说明哪些属于本机测试，哪些需要 Muse 或我人工确认。

最后给我：服务 HTTPS origin、如何安全给 Muse 配置凭据、正确的 conversation 参数示例、启停/刷新/重启方法，以及一段可转交给 Muse 的接入说明。若只是同步代码，保持当前运行实例不动。
```
