# 3 – Backup & restore

## Backup concept (3-2-1)
**3** copies of the data, on **2** different media, **1** off-site (and ideally one offline/immutable copy against ransomware).

| What | Method | Copy 1 (local) | Copy 2 (off-site) | Frequency | Retention |
|---|---|---|---|---|---|
| NW-LNX01: /etc, /home, Uptime Kuma, Zammad | restic (encrypted, deduplicated) | Second virtual disk `/mnt/backup` | S3 bucket / NAS at another site (`restic copy`) | Nightly 02:30 | 7 daily, 4 weekly, 6 monthly |
| NW-DC01: **system state** (AD, SYSVOL, registry) | Windows Server Backup | Dedicated backup disk E: | Copy of the backup folder to the NAS | Nightly 01:00 | 14 versions |
| NW-DC01: file shares | Windows Server Backup (volume) + Shadow Copies for quick user restores | E: | NAS | Nightly, shadow copies 07:00 + 12:00 | 14 days |
| Microsoft 365 (mail, OneDrive, SharePoint) | Microsoft retention + recycle bins; third-party M365 backup recommended in production | – | – | – | 93 days recycle bin / retention policies |

**RPO** (max. data loss): 24 h · **RTO** (max. downtime) for NW-DC01: 4 h

## Linux: restic
```bash
# Prepare (once)
sudo apt install -y restic
sudo openssl rand -base64 32 | sudo tee /root/.restic-pass >/dev/null && sudo chmod 600 /root/.restic-pass
sudo install -m 600 config/backup.env.example /etc/northwind-backup.env    # then edit it
sudo install -m 750 scripts/backup.sh /usr/local/sbin/northwind-backup.sh
sudo cp systemd/northwind-backup.* /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable --now northwind-backup.timer

# Test
sudo /usr/local/sbin/northwind-backup.sh --dry-run
sudo systemctl start northwind-backup.service && journalctl -u northwind-backup -n 50
systemctl list-timers | grep northwind
```
⚠️ Store a copy of the restic password **outside** the server (password manager). Without it the backup can't be decrypted.

## Windows: NW-DC01 system state
Add a dedicated backup disk first (on the Hyper-V host): `New-VHD C:\HyperV\VMs\NW-DC01\NW-DC01-backup.vhdx -SizeBytes 80GB -Dynamic`, then `Add-VMHardDiskDrive -VMName NW-DC01 -Path <that file>`; initialise it in NW-DC01 as **E:**.
```powershell
Install-WindowsFeature Windows-Server-Backup
wbadmin start systemstatebackup -backupTarget:E: -quiet
wbadmin get versions
```
Scheduled daily via Task Scheduler (`wbadmin start systemstatebackup -backupTarget:E: -quiet`, run as SYSTEM, 01:00).

## AD Recycle Bin (fast restore of deleted objects)
The most common AD "restore" isn't a disaster but a **user or OU deleted by mistake**.
```powershell
# Enable once (irreversible, forest-wide)
Enable-ADOptionalFeature 'Recycle Bin Feature' -Scope ForestOrConfigurationSet -Target (Get-ADForest).Name

# Restore a deleted user with all attributes and group memberships
Get-ADObject -Filter 'Name -like "*Schmidt*"' -IncludeDeletedObjects | Where-Object Deleted
Get-ADObject -Filter 'samAccountName -eq "anna.schmidt"' -IncludeDeletedObjects | Restore-ADObject
```

## Restore tests (do them, write them down)
| Date | What | How | Result | Duration |
|---|---|---|---|---|
| _yyyy-mm-dd_ | 3 config files NW-LNX01 | `restore-test.sh` | ☐ OK | _s_ |
| _yyyy-mm-dd_ | Complete Uptime Kuma data | restic restore to `/tmp`, start a second container on port 3002 with it | ☐ OK | _min_ |
| 2027-01-01 | NW-LNX01: `/etc/hostname`, `sshd_config`, `fstab` | restic | ☑ OK (3/3 identical) | 1 s |
| 2027-01-02 | Deleted AD test user `test.papierkorb` (member of GG_Sales) | AD Recycle Bin | ☑ OK, group restored | 0.2 s |
| _yyyy-mm-dd_ | Deleted file on `\\NW-DC01\Sales` | *Previous Versions* (shadow copy) | ☐ OK | _min_ |
| _yyyy-mm-dd_ | Whole NW-DC01 VM lost | New VM, Windows Server Backup bare-metal / system-state restore in DSRM | ☐ OK | _h_ (target RTO 4 h) |

Fill in this table with your own results. It's one of the most convincing things to show in an interview.

## Lab notes (2026-12-31 / 2027-01-01)
- **Second disk** hot-added in Hyper-V (`New-VHD` + `Add-VMHardDiskDrive`, VM running), formatted `mkfs.ext4 -L nwbackup /dev/sdb`, mounted by **label** with `nofail` (the server still boots if the disk is missing).
- **fstab typo:** `defaults, nofail` (with a space). In fstab, whitespace separates the columns, so `mount -a` reported *parse error at line 13 -- ignored*, and `/mnt/backup` silently stayed a plain folder on the **system disk** (`df -h /mnt/backup` showed `/dev/sda2`). A backup there would break the 3-2-1 rule without any error message. Fix: `sed -i 's/, nofail/,nofail/' /etc/fstab`, `systemctl daemon-reload`, `mount -a`. Lesson: always check with `df -h <path>` **where** a path really lives.
- **"Frozen" terminal:** the session did not react to typing. Causes checked: an invisible `sudo` password prompt, a paused terminal (Ctrl+S, resume with **Ctrl+Q**), and Hyper-V's *saved state*: Windows shutdown saved the VM, so the same frozen session came back after the laptop restart. `Restart-VM NW-LNX01 -Force` and a fresh SSH session solved it.
- The repository password was created with `openssl rand -base64 32 -out /root/.restic-pass` (mode 600, root only). Without it the backups can't be restored: in production it's stored in the password manager / vault.
