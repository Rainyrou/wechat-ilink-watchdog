# 给本地 Codex：维护、更新或迁移

替换路径和任务。不要把 token 值写进 prompt。

```text
请维护已有微信历史记录桥。

任务：<更新快照 / 重启服务 / 排查故障 / 将运行位置迁移到仓库模块>
仓库目录：<REPO_DIR>
当前运行代码目录：<OLD_CODE_DIR，未知请先核对>
读取器目录：<VIEWER_DIR>
状态目录：<STATE_DIR>
服务 origin：<HISTORY_ORIGIN>

先读 bridges/wechat-history/RUNBOOK.md，核对当前进程来自哪个代码目录、使用哪个状态目录。保持 token 和现有 Muse origin 配置，除非这次任务明确要求更换。

更新代码时用可审查的 Git 更新，不强制覆盖本地修改。迁移时先用旧目录 stop.ps1 停旧实例，再从新目录用相同 reader/state 配置启动；不要同时运行两份代码并刷新同一归档。

若需新消息，使用现有凭据刷新本桥副本，不调用获取新凭据的辅助脚本。refresh.ps1 尚未在真实部署中整体验证，首次运行请观察退出码；失败确认旧归档仍可用并恢复服务。不要修改微信源数据或把派生文件搬进仓库。

完成后执行单元测试和真实 HTTPS 查询，核对 token 未变化、Serve 仍为私网、snapshotAt 和核心查询正常。再提供给 Muse 一个简短的复测 prompt。只报告状态与条数，不输出 token 或聊天正文。没有实测的项目如实标注。
```
