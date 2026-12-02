# 8. Strengths, weaknesses and the philosophy in one place

Strengths:
- Free and open: no licence cost, you can inspect and change anything, no vendor lock-in.
- Stable and efficient: servers run for years; it runs well on old hardware (this laptop is from 2014 and still runs it).
- Secure by design: users and permissions, repositories, quick public fixes.
- Control: you can change almost every behaviour with text files and scripts.
- Automation: the shell makes repeated tasks easy to script.
- Runs everywhere: phones, routers, supercomputers (all of the top 500), cloud servers, cars, TVs.
- Community: huge public documentation (man pages, Arch Wiki, Debian docs, forums).

Weaknesses:
- Learning curve: terminal commands, concepts and inconsistent options.
- Fragmentation: many distributions, desktops and package formats.
- Hardware support is sometimes late or needs non-free drivers (new Wi-Fi, NVIDIA, fingerprint readers).
- Some software is unavailable (Adobe, some games, Microsoft Office native).
- The system trusts the administrator: a wrong command can destroy data.
- Documentation quality varies, and old online advice can be outdated or wrong for your version.

Philosophy to remember: small pieces, text everywhere, files as the universal interface, users own their machine, failures are visible in logs, and the fix is usually: read the error, search the logs, check config in `/etc`, change one thing, test.

How an AI helper should behave: prefer read-only commands first (`ls`, `df`, `ip`, `journalctl`), explain what a command does before running it, ask before anything that deletes, formats or changes permissions, and say when unsure instead of guessing a flag.
