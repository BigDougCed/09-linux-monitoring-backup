# 2 – Monitoring with Uptime Kuma

## Why Uptime Kuma
Simple, free, web UI, many monitor types and notification channels. It's a good fit for a 25-person company. Larger environments use **Checkmk** (German vendor, common in DACH), Zabbix or PRTG. The concepts (checks, thresholds, alerting, escalation) are the same.

## Monitors
Create them under *Add New Monitor* (see the table in the [README](../README.md#-monitoring-overview)). Settings that matter:
| Setting | Value | Reason |
|---|---|---|
| Heartbeat interval | 60 s for core services | Fast detection |
| Retries | 2 | Avoids alerts for a single lost packet |
| Resend notification | every 30 min while down | Nobody "forgets" an open outage |
| Tags | `core`, `cloud`, `backup` | Filtering and status page grouping |

### Backup heartbeat (push monitor)
1. *Add New Monitor* → type **Push**, heartbeat interval **90000 s** (25 h)
2. Copy the push URL into `KUMA_PUSH_URL` in `/etc/northwind-backup.env`
3. `backup.sh` calls it with `status=up` on success and `status=down` on failure
4. If the backup doesn't run at all (timer broken, server off), no push arrives → alert after 25 h

This catches the most dangerous backup failure: the one nobody notices.

## Notifications
*Settings › Notifications*:
| Channel | Used for |
|---|---|
| E-mail (SMTP) to `it-alerts@` | All monitors |
| Microsoft Teams (Workflows webhook) | Channel *IT-Betrieb*, core services only |

Test: shut down NW-DC01 → within ~3 minutes alerts for *NW-DC01 reachable*, *AD DNS*, *LDAP*, *File shares*. That's what tells you it's the server, not four separate problems.

## Status page
*Status Pages › New*: `status.northwind.internal` with groups *Arbeitsplatz & Anmeldung*, *E-Mail & Teams*, *Service Desk*. Linked from the intranet so users can check before calling. During a major incident ([project 10](https://github.com/BigDougCed/10-major-incident-capstone)) an **incident banner** is posted there.

📸 `screenshots/kuma-dashboard.png`, `screenshots/kuma-alert.png`, `screenshots/status-page.png`

## Lab notes (2026-12-30)
- **Microsoft 365 monitor red (0 %)** while everything else was green: `outlook.office.com` answers an anonymous request with a **redirect** to the sign-in page, and Kuma only accepts 2xx by default. Fix: *Max. Redirects 0*, accepted status codes **200-299 and 300-399**. Logic: any answer from the front door, even a redirect, means the service is up; a timeout or 5xx means it isn't. The two red bars in the screenshot are from before the fix.
- **No Zammad monitor:** in this lab Zammad runs in Docker on the admin laptop and listens on `127.0.0.1` only, so NW-LNX01 can't reach it. In production it would run on the server and get an HTTP keyword monitor.
- Copying `compose.yaml` again without `sudo` failed with *Permission denied*: `/opt/uptime-kuma` belongs to root, and the first copy (with sudo) had already worked. `sudo ls -la` showed the file and the `data` folder from the first start.
