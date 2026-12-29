# 给 Muse：接入与验收

把 `<HISTORY_ORIGIN>` 替换成本机 Serve 实际返回的 HTTPS origin，token 不填在这里。

```text
请接入我 Windows 电脑上的微信历史记录桥，并做实际验收。

服务 origin：<HISTORY_ORIGIN>
仓库说明：https://github.com/Rainyrou/wechat-ilink-watchdog/tree/main/bridges/wechat-history

先确认你已经加入与这台电脑相同的 Tailscale 网络。若已有 Tailscale 连接器就复用它；若使用 Linux 系统客户端则按官方方式安装并运行 tailscale up，将需要我打开的授权链接交给我。不要在云端安装微信或本地数据库读取器。

先不带凭据请求 /bridge/status，应返回 401。然后对上述 HTTPS origin 发起安全凭据录入，注入 Authorization: Bearer <TOKEN>。让我在安全字段填写 token，不在聊天里索要或回显。若字段已选 Bearer 类型，不要重复添加前缀。

使用现有安全凭据读取 /bridge/docs，按它的准确参数调用：
1. /bridge/status：200 且 ready。
2. /api/status：检查 snapshotAt 和 autoSync。
3. /api/conversations?limit=1000：取 items 与 total，注意分页。
4. 从 items 选择 isGroup=true、count>=20 的群，原样取 id，URL 编码后调用 /api/messages?conversation=<id>&limit=20。参数名是 conversation，不是 conversationId、id 或 chatId，保留 @chatroom 后缀。
5. 使用一个已知关键词搜索 /api/search，确认真实命中。
6. 选择已有消息所在日期，用同一 conversation 和 from/to 做日期查询，确认时间范围正确。

只报告状态码、数量、快照时间与未完成项目，不需要把消息正文、群名或 token 发回本地 Codex。不要把会话列表默认返回的 100 项说成总数，也不要把本机归档范围说成手机或账号的全部历史。

若失败，给出失败步骤和错误类型；400 missing_conversation 时按文档改参数，404 时重新取真实会话 ID。不要猜测接口名或删除 ID 后缀。
```
