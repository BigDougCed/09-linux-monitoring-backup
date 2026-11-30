# 4 – Linux commands for troubleshooting

| Question | Command |
|---|---|
| Is the server overloaded? | `uptime`, `top` / `htop`, `free -h` |
| Is the disk full? | `df -h`, then `sudo du -xh / --max-depth=1 \| sort -h \| tail` |
| Which service failed? | `systemctl --failed`, `systemctl status <service>` |
| What happened? (logs) | `journalctl -u <service> --since "1 hour ago"`, `journalctl -p err -b` |
| Who logged in / failed logins? | `last -n 20`, `journalctl -u ssh --since today \| grep -i fail` |
| IP / routes / DNS | `ip -br a`, `ip r`, `resolvectl status`, `dig nw-dc01.corp.northwind.internal @10.10.10.10` |
| Which ports are listening? | `sudo ss -tulpn` |
| Can I reach a port? | `nc -zv 10.10.10.10 389`, `curl -I http://10.10.10.20:8080` |
| Firewall | `sudo ufw status numbered` |
| Docker containers | `docker ps -a`, `docker logs --tail 100 <name>`, `docker compose ps` |
| Pending updates / reboot needed? | `apt list --upgradable`, `ls /var/run/reboot-required` |
| File permissions | `ls -l`, `namei -l /path/to/file`, `sudo chown`, `chmod` |

## Typical scenario: "Zammad is slow / not loading"
1. `uptime` + `free -h`: memory exhausted? (Elasticsearch needs RAM)
2. `df -h`: disk full? (Docker images/logs: `docker system df`)
3. `docker compose ps` in the Zammad folder: containers restarting?
4. `docker compose logs --tail 100 zammad-railsserver`
5. Fix, then check the Uptime Kuma history: when did it start? What changed then?
