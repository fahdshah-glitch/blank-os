# 1. What Linux is, and the big idea behind it

Linux is a kernel: the core program that sits between hardware (CPU, memory, disks, network cards) and the programs you run. A full operating system called "Linux" (Debian, Ubuntu, Fedora, Arch) is the Linux kernel plus the GNU tools, a shell, a package manager, a desktop and many other parts. The kernel was started in 1991 by Linus Torvalds. The tools came from the GNU project (Richard Stallman, 1983), whose aim was a free Unix-like system. So "Linux" in daily speech means kernel + GNU userland + a distribution's choices.

The big idea comes from Unix (1969, Ken Thompson and Dennis Ritchie at Bell Labs):
- Build small programs that each do one thing well.
- Make programs work together through simple text streams (pipes).
- Treat almost everything as a file, so one set of tools works on many things.
- Keep mechanism separate from policy: the kernel offers capabilities, tools and users decide how to use them.
- Prefer plain text for configuration and data, so humans and programs can both read it.

Free software: the source code can be read, changed and shared (GPL licence for the kernel). That is why thousands of companies and volunteers improve it, and why there are hundreds of distributions. Nobody owns it, and no single company can switch it off.

Why this matters when you use it: if you understand the ideas (small tools, text, files, permissions, processes), you can predict how an unfamiliar part behaves instead of memorising commands.
