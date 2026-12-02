# 2. Everything is a file, and how the filesystem is laid out

There is one tree starting at `/` (root). Disks are attached ("mounted") onto folders in that tree, not given letters like C:. A USB stick might appear at `/media/blank/STICK`.

Key places:
- `/home` your files. `/root` the administrator's home.
- `/etc` system configuration, mostly plain text files. Editing these changes how the system behaves.
- `/var` data that changes: logs (`/var/log`), caches, databases, mail.
- `/usr` installed programs and libraries (`/usr/bin`, `/usr/lib`, `/usr/share`). `/bin`, `/sbin` link into it on modern systems.
- `/tmp` temporary files, cleared on reboot. `/opt` self-contained add-on software.
- `/dev` devices as files: `/dev/sda` a disk, `/dev/null` throws data away, `/dev/random` random numbers.
- `/proc` and `/sys` are live windows into the kernel: `/proc/cpuinfo`, `/proc/meminfo`, a folder per running process. They are not real files on disk; reading them asks the kernel.
- `/boot` kernel and boot loader files. `/mnt` and `/media` for mounted drives.

"Everything is a file" means disks, terminals, sockets and kernel settings are read and written with the same operations (open, read, write, close). So `cat /proc/meminfo` shows memory and `echo 1 > /sys/class/...` can change a setting.

Filesystems (ext4, btrfs, xfs, FAT/exFAT for sticks, NTFS for Windows disks) decide how data is stored on a partition. A file name points to an "inode" that holds the data location and permissions. Hard links are extra names for the same inode; symbolic links (symlinks) are small files that point to a path.

Weakness: the layout has grown over decades, so the same thing may live in several places, and different distributions differ in small ways.
