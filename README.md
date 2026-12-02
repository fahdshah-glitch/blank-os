# Blank OS

**An AI operating system with no clutter: one bar, your voice, and an assistant that does the rest.**

Blank OS replaces the desktop full of icons, menus and settings screens with a single text and voice bar. You say what you want ("make it purple", "play my music", "find a cheap flight to Orlando", "build me a workout timer") and Blank does it. It uses a local AI on your own machine for everyday tasks and Claude for the hard ones.

Say **"Hey Jarvis"** and talk. That's the whole interface.

## See it in action

<p align="center"><img src="media/demo-chat.gif" width="480" alt="Talking to Jarvis on Blank OS"></p>

| Jarvis checking drivers and building an app with the local AI | Full system check |
|---|---|
| ![Chat](media/screenshot-chat.jpg) | ![System check](media/screenshot-system-check-1.jpg) |

More demos: [AI monitor (live GPU and AI speed)](media/demo-ai-monitor.gif) · [Earlier build on the Dell](media/demo-old-dell.gif) · [System check, part 2](media/screenshot-system-check-2.jpg)

*These are phone recordings of the laptop screen, so expect some glare and wobble.*

> ## ⚠️ Built for specific hardware
> Blank OS was created **specifically for two laptops**: a **Dell Inspiron 17 5737** and an **HP OMEN 16 (16-ap1xxx: Ryzen 9 8940HX, RTX 5070 Laptop)**. The kernel config, drivers, firmware, GPU setup, Wi-Fi fixes and performance tuning are all written for those exact machines (see [`HARDWARE.md`](HARDWARE.md)).
>
> **It is not a general-purpose OS.** On other hardware it may not boot, may lack drivers, or may behave unpredictably. If you try it on something else, use a spare machine or a live USB, back up your data first, and expect to adapt the build scripts. Nothing here comes with any warranty (see [LICENSE](LICENSE)).

---

## What it does

- **One bar for everything.** Every setting and customization (look, colours, backgrounds, voice, name) happens by talking or typing. There are no settings screens.
- **Hands-free "Jarvis mode."** Wake word, natural voice replies, and you choose the assistant's name and voice.
- **Local AI first.** Everyday requests run offline through Ollama (Qwen on the OMEN, smaller models on the Dell). Harder requests go to Claude, and with your permission the answers become lessons so the local AI handles them next time.
- **Apps made on the go.** There are no pre-built apps. Ask for one and Claude writes a small sandboxed app for that task. Apps you use often are kept, and unused ones are removed.
- **Money rule.** Blank never spends money or makes a payment without the owner's approval.
- **Protection.** Network-wide ad, tracker, malware and phishing blocking, scam-phrase warnings, PIN lock, and an encrypted install (LUKS2, AES-256).
- **Family accounts.** Separate adult and kids' accounts with their own themes, safe browsing, and kids' lessons and daily challenges.
- **Repair mode.** Blank can diagnose and fix itself from the inside. Every command is shown with a plain-English reason and only runs after the owner clicks Allow.
- **Plus:** an Outlook-style mail and calendar, a file explorer with USB, disc and unzip support, screen casting, a 3D studio, photo-to-3D, local text-to-image, an AI performance monitor in the task manager, a phone remote (`ui/phone.html`), and a built-in Linux course in [`docs/linux-course`](docs/linux-course).

## Bring your own Claude API key

**This repository contains no API keys.** On first-run setup, Blank asks each user for **their own** Claude API key (from [console.anthropic.com](https://console.anthropic.com)). It is stored only on that machine (`/opt/blank-os/state/secrets.json`, readable by the owner only). All Claude usage is billed to whoever enters the key. Blank also works without a key in local-AI-only mode, with fewer features.

## What's in this repo

| Folder | What it is |
|---|---|
| `brain/brain.py` | The brain: routes each request to device actions, the local AI or Claude; voice; safety rules |
| `ui/` | The Blank interface, task manager / AI monitor, phone remote, and built-in apps |
| `system/` | Background services and helper scripts (install, update, repair, Wi-Fi, NVIDIA, screen and more) |
| `build/` | Builds the bootable USB image (`build-blank-os.sh`, package list, setup hooks) |
| `kernel/` | Kernel config for the Dell Inspiron 17 5737 |
| `docs/` | Dual-boot guide for the HP OMEN 16 and a 10-part Linux course |
| `tools/checkstick/` | A USB stick that checks a computer's hardware before Blank is designed for it |
| `HARDWARE.md` | Every part of the Dell and the driver Blank uses for it |
| `update.sh` | Applies an update package to an installed Blank |

## Building (for the supported hardware)

Blank is built on Debian with `live-build`. You need a Debian or Ubuntu machine with internet access, root, about 20 GB free, and 30–90 minutes:

```bash
sudo bash build/build-blank-os.sh               # Dell Inspiron 17 5737
sudo BLANK_OMEN=1 bash build/build-blank-os.sh  # HP OMEN 16
```

Write the resulting `.iso` to a USB stick (Rufus in **DD Image mode**, or `dd`), then boot from it (**F12** on the Dell, **F9** on the OMEN). The first-run setup asks for your name, the assistant's name, voice, colour, city and your own Claude key.

- **To install next to Windows on the HP OMEN 16** (Windows kept intact), follow [`docs/DUAL-BOOT-OMEN.txt`](docs/DUAL-BOOT-OMEN.txt).
- **Installing to an internal drive erases what's there** unless you use the dual-boot route. Back up first.

## Current status

Version **0.25.16**. It's a working personal project used daily on the hardware above, not a finished product. Known gaps are listed in the repair-mode notes below. Some OMEN-specific build hooks and the maintainer source tree (`src/`, `tests/`) aren't in this snapshot yet.

## Notes for repair mode and maintainers

- **Ad/malware blocking uses `/etc/hosts`, not a DNS server.** `blank-blocklist` rebuilds it daily. Refused lookups to `127.0.0.1:53` early at boot are harmless.
- **Fixes must last.** `/opt/blank-os/ui`, `brain` and `bin` are replaced by every update. Put lasting fixes in `/etc` or systemd drop-ins, marked `keep=true`, which saves them to `state/keep_fixes.json`.
- **Refresh mode** (`blank-update --refresh`, or say "refresh Blank") re-applies the saved package without touching `/opt/blank-os/state` or `/home/blank`.
- **Updates need the owner.** A newer package is only reported until the owner says "update".
- **Known gap:** the root helper token is readable by the `blank` user, so the brain is trusted with root commands (repair still needs on-screen approval). A PIN-gated helper is planned.

## Contributing

Ideas, bug reports and ports to other hardware are welcome. Open an issue first and describe your machine. If you get Blank running on different hardware, please share what you changed.

## License

[MIT](LICENSE) © 2026 Syed Fahd Imtiaz. You're free to use, change and share Blank OS, as long as the copyright notice stays with it.

Blank OS installs third-party software (Debian, Linux, Ollama, AI models, three.js and others), each under its own license.
