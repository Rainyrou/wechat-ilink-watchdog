# WeChat iLink Watchdog

Watchdog, maintenance, push queue and status tooling for a Muse agent
connected to WeChat over Tencent's official iLink protocol.

- `hooks/ilink-watch-wrapper.sh` — 5s poll wrapper (warm-wait aware)
- `hooks/ilink-wechat-watch.sh` — hook entry script
- `hooks/ilink-maintenance.sh` — 120s maintenance: watchdog health check
  (alerts any hour), stuck pending, snapshot refresh, memory merge gating
- `hooks/*-hook.json` — hook definitions (poll interval + worker prompt)
- `scripts/send_wechat_brief.sh` — proactive push with failure queue
  (24h expiry, 20 cap, latest-brief-only flush) and quota guard
  (non-alerts queue at 9 outbound/cycle, alerts always send)
- `scripts/wechat_status.sh` — health, token age, quota used, queue depth

No credentials included. Paths assume `~/wechat-bridge`, `~/wechat-data`,
`~/wechat-state`, `~/hooks/state`.

## Local chat-history access

[`bridges/wechat-history/`](bridges/wechat-history/) adds a Windows-side
history-query bridge for Muse. It reuses an existing local archive reader,
adds token authentication, and exposes the service over Tailscale Serve HTTPS.
It supports conversations, recent messages, keyword search, date ranges and
message context for locally archived private and group chats.

| Component | Runs on | Purpose |
| --- | --- | --- |
| `hooks/`, `scripts/` | Muse/Linux | iLink watchdog, maintenance and push tooling |
| `bridges/wechat-history/` | Windows with existing archive tools | Main-account chat-history queries over Tailscale |

The two components deploy independently. The history bridge's reader remains
an external local dependency, matching this repository's glue-layer approach.
See its README for configuration, token setup, verification, refresh and
shutdown. Database copies, tokens, machine addresses and deployment reports
are not included in this repository.

## Dependency: upstream bridge (separate project)

This repo is only the glue layer (watchdog, maintenance, push queue,
quota guard, reminders, status). The WeChat iLink bridge itself is a
separate upstream open-source project and is NOT vendored here:

- Upstream: https://github.com/gfydfhcf/wechat-ilink-muse-bridge (MIT)
- Expected local layout: bridge cloned at `~/wechat-bridge`, data at
  `~/wechat-data`, hook state at `~/wechat-state`, glue state at
  `~/hooks/state`.
- Why separate: upstream is ~7.7k lines and actively maintained;
  keeping it separate makes upstream updates a pull instead of a
  manual merge, and keeps this layer small and reviewable.
- Install order: clone upstream, QR-login and bind owner per its
  README, then install the hooks/scripts from this repo.
