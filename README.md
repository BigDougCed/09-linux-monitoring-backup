<p align="center"><img src="assets/banner.svg" alt="Linux, Monitoring &amp; Backup" width="100%"></p>

<p align="center"><a href="https://github.com/BigDougCed/09-linux-monitoring-backup/actions/workflows/ci.yml"><img src="https://github.com/BigDougCed/09-linux-monitoring-backup/actions/workflows/ci.yml/badge.svg" alt="CI"></a> <img src="https://img.shields.io/badge/Ubuntu_26.04-E95420?style=flat-square&logo=ubuntu&logoColor=white" alt="Ubuntu 26.04"> <img src="https://img.shields.io/badge/Bash-4EAA25?style=flat-square&logo=gnubash&logoColor=white" alt="Bash"> <img src="https://img.shields.io/badge/Docker-2496ED?style=flat-square&logo=docker&logoColor=white" alt="Docker"> <img src="https://img.shields.io/badge/Uptime_Kuma-5CDD8B?style=flat-square&logo=uptimekuma&logoColor=black" alt="Uptime Kuma"> <img src="https://img.shields.io/badge/restic-3B5998?style=flat-square" alt="restic"></p>

> [!NOTE]
> **Status: built and tested in my lab (December 2026 – January 2027).** Ubuntu Server 26.04 LTS, hardening, Uptime Kuma with ntfy alerts, restic backups to a separate disk with a nightly timer, restore test and AD Recycle Bin: all results with screenshots below.
> *DE: Im Lab aufgebaut und getestet – alle Ergebnisse mit Screenshots.*

> [!NOTE]
> **Kurzfassung (DE):** Betrieb eines Ubuntu-Servers (NW-LNX01) für die fiktive *Northwind Handel GmbH*: **Härtung** per Skript (SSH nur mit Schlüssel, Firewall, fail2ban, automatische Sicherheitsupdates), **Monitoring** aller Lab-Dienste mit Uptime Kuma (DC, DNS, LDAP, Dateifreigaben, Ticketsystem, Internet, Microsoft 365) inkl. Alarmierung, und ein **Backup-Konzept nach der 3-2-1-Regel** mit restic (verschlüsselt, Aufbewahrung, Integritätsprüfung) sowie dokumentierten **Wiederherstellungstests**, auch für den Domänencontroller (Systemstatus-Sicherung, AD-Papierkorb).

## Goals
1. A Linux server that is secure by default and documented
2. IT notices outages **before** users call the service desk
3. Backups that are **tested**: every restore is timed and logged

## Server
| Item | Value |
|---|---|
| Host | NW-LNX01, Ubuntu Server 26.04 LTS, 10.10.10.20 ([project 01](https://github.com/BigDougCed/01-homelab-build)) |
| Services | Docker, Uptime Kuma (3001), Zammad ([project 06](https://github.com/BigDougCed/06-helpdesk-ticketing-zammad), 8080) |
| Admin access | SSH key only, user `cedric`, sudo |

## What's in this repo
| Path | Purpose |
|---|---|
| [`scripts/harden-ubuntu.sh`](scripts/harden-ubuntu.sh) | Updates + unattended-upgrades, SSH hardening (no root, key-only once a key exists), UFW, fail2ban, sysctl; `--dry-run` supported |
| [`docker/uptime-kuma/compose.yaml`](docker/uptime-kuma/compose.yaml) | Monitoring stack |
| [`scripts/backup.sh`](scripts/backup.sh) | restic backup of /etc, /home, Uptime Kuma, Zammad; retention 7/4/6; weekly integrity check; reports to Uptime Kuma |
| [`scripts/restore-test.sh`](scripts/restore-test.sh) | Restores files from the latest snapshot, compares checksums, logs duration |
| [`systemd/`](systemd/) | Service + timer: backup every night at 02:30 |
| [`config/backup.env.example`](config/backup.env.example) | Repository location and password file (template, no secrets) |

## Guides
| Guide | Topic |
|---|---|
| [docs/01-server-setup.md](docs/01-server-setup.md) | Install, SSH keys, hardening, the Docker/UFW gotcha |
| [docs/02-monitoring.md](docs/02-monitoring.md) | Uptime Kuma monitors, alerting, status page |
| [docs/03-backup-restore.md](docs/03-backup-restore.md) | 3-2-1 concept, restic, NW-DC01 system state, AD Recycle Bin, restore test log |
| [docs/04-linux-helpdesk-commands.md](docs/04-linux-helpdesk-commands.md) | Linux commands I use for troubleshooting |

## Monitoring overview
| Monitor | Type | Target | Interval | Why |
|---|---|---|---|---|
| NW-DC01 reachable | Ping | 10.10.10.10 | 60 s | Basic availability |
| AD DNS | DNS | `nw-dc01.corp.northwind.internal` @10.10.10.10 | 60 s | No DNS = no logon, no shares |
| LDAP | TCP port | 10.10.10.10:389 | 60 s | Domain logons |
| File shares | TCP port | 10.10.10.10:445 | 120 s | S:, A:, W:, P: drives |
| Internet | Ping | 1.1.1.1 | 60 s | Separates "our problem" from "ISP problem" |
| Microsoft 365 | HTTP | `https://outlook.office.com`, max. redirects 0, accepted 200-299 + **300-399** | 300 s | Cloud reachability |
| Nightly backup | **Push** (heartbeat) | from `backup.sh` | 25 h | Alerts if the backup **didn't run** at all |

## Lab evidence
- [x] NW-LNX01 installed: Ubuntu Server **26.04.1 LTS** (current LTS, 5 years of support; not the 9-month interim release 26.10), static `10.10.10.20/24`, gateway `10.10.10.1`, DNS `10.10.10.10` with search domain `corp.northwind.internal`, DC reachable → [screenshot](screenshots/ubuntu-network.png)
- [x] `harden-ubuntu.sh` (dry run first, then real): UFW default deny incoming, only 22/3001/8080 from `10.10.10.0/24`; SSH `permitrootlogin no`, `passwordauthentication no` (key-only, ed25519 key with passphrase), `allowusers cedric`; unattended-upgrades and fail2ban active. Second SSH session tested before closing the first → [screenshot](screenshots/hardening.png)
- [x] fail2ban: 5 root login attempts from NW-WS-001 (`not allowed because not listed in AllowUsers`) → **10.10.10.100 banned**, then unbanned with `fail2ban-client set sshd unbanip` → [screenshot](screenshots/fail2ban.png)
- [x] Uptime Kuma (Docker, bound to `10.10.10.20:3001`) with 6 monitors, all green: DC ping, AD DNS, LDAP 389, SMB 445, internet, Microsoft 365 → [screenshot](screenshots/kuma-dashboard.png)
- [x] Outage test: NW-DC01 shut down → DC, DNS, LDAP, SMB **and Microsoft 365** red, internet green; push alerts via **ntfy** on the phone within ~1 min (`EHOSTUNREACH`, `queryA ETIMEOUT`) → [dashboard](screenshots/kuma-alert.png) · [phone](screenshots/kuma-alert-phone.png) (topic name removed). Finding: M365 went red only because the server's **only DNS server is the DC** → [details](docs/02-monitoring.md#outage-test-2026-12-31)
- [x] First restic backup to a **separate virtual disk** (`/dev/sdb` → `/mnt/backup`, ext4 label `nwbackup`): 1,127 files, 4.3 MiB deduplicated/compressed to 1.4 MiB, Uptime Kuma stopped and restarted for a consistent SQLite copy, retention 7/4/6 applied → [screenshot](screenshots/restic-snapshots.png)
- [x] Restore test: 3 files restored from the latest snapshot and compared byte by byte, `ok=3 diff=0 duration=1s`, logged to `/var/log/northwind-restore-test.log`; nightly systemd timer active (next run 02:39, randomized delay, `Persistent=true`) → [screenshot](screenshots/restore-test.png)
- [x] AD Recycle Bin enabled on NW-DC01; test user in `GG_Sales` deleted (`Deleted: True`) and restored with `Restore-ADObject` in **0.2 s**, **group membership kept** → [screenshot](screenshots/ad-recycle-bin.png)

## Skills shown
Linux administration (Ubuntu, systemd, apt, SSH, UFW, fail2ban) · Bash scripting (ShellCheck clean) · Docker Compose · monitoring & alerting · backup strategy (3-2-1, retention, encryption) · restore testing · Windows Server Backup · AD Recycle Bin

---

<p align="center"><sub><a href="https://github.com/BigDougCed/08-network-lab-packet-tracer">08 Network lab</a> &nbsp;·&nbsp; <a href="https://github.com/BigDougCed">Portfolio</a> &nbsp;·&nbsp; <a href="https://github.com/BigDougCed/10-major-incident-capstone">10 Major incident capstone</a></sub></p>
