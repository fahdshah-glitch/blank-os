# 10. History and ecosystem

1969 Unix at Bell Labs. 1983 GNU project starts. 1991 Linus Torvalds posts the first Linux kernel as a student hobby. 1992 Linux gets the GPL licence. 1993 Debian is founded; Slackware appears. 1996 Tux the penguin becomes the mascot. 2004 Ubuntu launches. 2007 Android (Linux kernel) is announced. 2010s Linux dominates servers, cloud, containers (Docker, Kubernetes). 2015 systemd becomes standard in most distributions. Today Wayland replaces the older X11 display system.

Ecosystem: the kernel is developed through a mailing-list process with maintainers per area, merged by Torvalds about every 9 to 10 weeks. Companies (Red Hat, Google, Intel, Microsoft, Canonical, SUSE) employ many kernel developers. Debian is run by volunteers under a social contract. Free software versus open source are two names for similar ideas with different emphasis (freedom versus practical collaboration).

Where Blank OS fits: Blank is Debian 13 with the labwc desktop, a Chromium-based interface, and a Python assistant ("Claudia") using local models through Ollama. Understanding the layers (kernel, systemd services, helper, browser UI, assistant) helps diagnose problems: most Blank faults are one of network, a service not running, a driver, or low RAM.
