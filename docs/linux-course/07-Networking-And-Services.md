# 7. Networking and services

Linux has a full network stack in the kernel and is the base of most servers, routers and phones (Android uses the Linux kernel). Basics: every network interface (`wlp2s0` for Wi-Fi, `enp1s0` for cable) has an IP address. `ip addr` shows them, `ip route` shows the route out, `ping` tests reachability, `ss -tulpn` shows which programs are listening on which ports, `nmcli` manages Wi-Fi and connections (NetworkManager).

Names: DNS turns names into addresses; the settings live in `/etc/resolv.conf` or systemd-resolved. If pinging an address works but a name does not, DNS is the fault.

Ports and services: a service listens on a port (SSH 22, web 80/443). A firewall decides what may reach it. `ssh user@host` opens a secure remote shell, `scp`/`rsync` copy files, `curl`/`wget` fetch web pages.

Troubleshooting order: cable or Wi-Fi connected? Has an IP address? Can reach the router? Can reach an outside IP (`ping 1.1.1.1`)? Can resolve names (`ping example.com`)? Read `journalctl -u NetworkManager` for errors.

Strength: very reliable and tunable, scriptable, same tools on a laptop and a data centre. Weakness: configuration is spread over several tools (NetworkManager, systemd-networkd, netplan), so guides for one distribution may not fit another.
