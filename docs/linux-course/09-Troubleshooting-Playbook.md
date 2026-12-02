# 9. Troubleshooting playbook

General method: 1) describe the symptom exactly. 2) check logs: `journalctl -b` (this boot), `journalctl -p err -b` (errors only), `dmesg` (kernel and hardware). 3) check the resource: disk (`df -h`), memory (`free -h`), CPU (`top`). 4) change one thing, test, undo if no help.

Disk full: `df -h` shows which filesystem; `du -sh /var/* | sort -h` finds large folders; clean old logs with `journalctl --vacuum-size=200M`; `apt clean` removes downloaded packages.
Slow system: `top` shows the heavy process; low RAM with heavy swap use is the usual cause on small machines.
No sound/Wi-Fi/graphics: usually a driver or firmware package missing; check `lspci`, `lsusb`, `dmesg | grep -i firmware`.
Program won't start: run it from a terminal to see the error message; "permission denied" means check `ls -l` and ownership; "command not found" means not installed or not in PATH.
Service failed: `systemctl status NAME` and `journalctl -u NAME`.
Won't boot: boot a live USB, mount the disk, read logs, repair or reinstall the boot loader; keep backups of `/home`.
Package broke: `apt --fix-broken install`, `dpkg --configure -a`.

Safety rules: back up before big changes; never run `dd`, `mkfs`, `rm -rf` or `chmod -R` on a path you have not double-checked; prefer `ls` to preview what a wildcard will match.
