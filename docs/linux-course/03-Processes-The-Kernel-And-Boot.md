# 3. Processes, the kernel and how the computer starts

A program is a file; a process is that program running. Each process has a number (PID), an owner, its own memory, and open files. The kernel schedules processes onto CPU cores, gives each its memory, and stops them from reading each other's memory.

Start-up order: firmware (BIOS/UEFI) starts, loads the boot loader (GRUB), which loads the kernel and an initial RAM disk. The kernel starts the first process, PID 1, which on most distributions is `systemd`. It starts everything else (network, login, desktop). If a part of this chain breaks, the machine does not boot, which is why live USB sticks are used for rescue.

Services (also called daemons) are background processes. With systemd you use `systemctl status|start|stop|enable NAME` and read logs with `journalctl`. Units are text files describing what to run and in what order.

Process tools: `ps`, `top`/`htop` (see what uses CPU and RAM), `kill PID` (ask a process to stop; `kill -9` forces it), `nice` (lower priority). Processes talk through pipes, sockets and signals.

Memory: programs get virtual memory; the kernel uses spare RAM as a disk cache, so "free" memory looking low is normal. If RAM runs out the kernel may use swap (disk) and, in the worst case, the OOM killer ends a process.

Drivers: most hardware drivers are kernel modules (`lsmod`, `modprobe`). Missing or non-free drivers (some Wi-Fi chips, NVIDIA graphics) are the most common hardware problems.
