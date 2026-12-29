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
