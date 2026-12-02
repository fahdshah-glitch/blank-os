# 4. Users, permissions and security

Linux is multi-user by design. Every file and process belongs to a user and a group. `root` (user ID 0) can do anything, so ordinary work is done as a normal user and `sudo` is used for single administrator actions.

Permissions: each file has read (r), write (w) and execute (x) for three sets: owner, group, others. `ls -l` shows `-rwxr-xr--`. `chmod` changes them (`chmod 644 file`, `chmod +x script`), `chown` changes the owner. For a folder, x means "may enter it".

Why this is a strength: a program run by a normal user cannot damage the system or other users' files. A virus usually cannot install itself system-wide without a password. Software comes from signed repositories rather than random websites, which lowers risk.

Other layers: firewalls (nftables/ufw), SSH keys for remote access, AppArmor or SELinux that confine programs, containers and namespaces that isolate groups of processes, disk encryption (LUKS).

Weaknesses: one wrong command with `sudo` (like `rm -rf /` or writing to the wrong disk with `dd`) is not stopped, because Linux assumes you meant it. Malware still exists, mainly through stolen passwords, weak services and add-on scripts. Rule: never paste a command you do not understand, and double-check disk names before formatting.
