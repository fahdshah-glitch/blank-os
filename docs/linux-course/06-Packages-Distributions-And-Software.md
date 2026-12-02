# 6. Packages, distributions and software

A distribution (distro) bundles the kernel, tools, a package manager and defaults. Families: Debian (Debian, Ubuntu, Mint, Raspberry Pi OS; packages `.deb`, tool `apt`/`dpkg`), Red Hat (Fedora, RHEL, Rocky; `.rpm`, `dnf`), Arch (rolling, newest software; `pacman`). Blank OS is built on Debian 13.

Package managers install software from trusted repositories along with every dependency, check signatures, and remove or update it cleanly: `apt update`, `apt install NAME`, `apt remove NAME`, `apt upgrade`. This is safer and tidier than downloading installers.

Release styles: stable (Debian: older, well-tested versions, fewer surprises) versus rolling (Arch: always newest, more breakage risk). Other formats that carry their own libraries: Flatpak, Snap, AppImage; they are easier to install but larger and sometimes slower.

Desktops are separate from the system: GNOME, KDE Plasma, Xfce, and Wayland compositors such as labwc (used by Blank). You can swap the desktop without changing the rest.

Compiling from source is possible because the source is open (`./configure && make && make install`), but prefer packages.

Strengths: choice, free software, one command updates everything. Weaknesses: too many choices confuse beginners; some commercial software (certain games, Adobe, some drivers) is missing or needs workarounds.
