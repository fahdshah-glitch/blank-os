# Blank OS — Hardware & Driver Map
Target: **Dell Inspiron 17 5737**, from msinfo32 report of 2026-11-11.

| Part | Exact chip (PCI ID) | Linux driver | Firmware needed | Status |
|---|---|---|---|---|
| CPU | Intel Core i7-4500U (Haswell, 2C/4T, AVX2+FMA) | intel_pstate, coretemp, intel_rapl | intel-microcode | Full support |
| RAM | 16 GB as 2 × 8 GB DDR3L (dual channel, owner confirmed) — the 5737's maximum | — | — | Full speed; no upgrade possible or needed |
| Integrated graphics | Intel HD 4400 (8086:0A16) | i915 | none (i915 on Haswell needs none) | Full support — drives the screen |
| Discrete graphics | AMD Radeon HD 8870M 2GB (1002:6821, GCN 1.0 "Southern Islands") | amdgpu (with `amdgpu.si_support=1 radeon.si_support=0`) | firmware-amd-graphics | Works; used only for AI offload via Vulkan, screen stays on Intel |
| Screen | 1600×900 @ 60 Hz internal panel | i915 + backlight class | — | Full support |
| HDMI port | Intel display output (Haswell DDI) + HDMI audio | i915 (video), snd_hda_codec_hdmi (sound) | none | Full support; external screen or TV, mirror or extend |
| Wi‑Fi | Intel Dual Band Wireless-AC 7260 (8086:08B1) | iwlwifi + iwlmvm | firmware-iwlwifi (iwlwifi-7260-17.ucode) | Full support |
| Bluetooth | Intel 7260 (USB) | btusb + btintel | firmware-iwlwifi (ibt-hw) | Full support |
| Ethernet port | Realtek RTL8101/8136 Fast Ethernet, 100 Mbps (10EC:8136) | r8169 | firmware-realtek (rtl8107e) | Full support; plug-in auto connects |
| Audio | Realtek ALC283 (HDA codec 10EC:0283) + HDMI audio | snd_hda_intel, snd_hda_codec_realtek, snd_hda_codec_hdmi | none | Full support (mic used for wake word) |
| Touchpad | Dell / Synaptics (PS/2 + SMBus) | psmouse (synaptics) / rmi_smbus, i2c_i801 | none | Full support |
| Keyboard | PS/2 | atkbd, i8042 | none | Full support |
| USB | Intel 8 Series xHCI USB 3.0 (8086:9C31) | xhci_hcd | none | Full support |
| SATA | Intel 8 Series AHCI (8086:9C03) | ahci | none | Full support |
| SSD | Fanxiang S101 1TB (SATA) | ahci + ext4 | none | Full support |
| DVD | HL-DT-ST GU90N | sr_mod | none | Optional, left as a module |
| Webcam | Built-in (confirmed by owner; internal USB UVC camera) | uvcvideo | none | Full support; used for Blank OS camera features |
| Battery / AC / fan / hotkeys | Dell ACPI | acpi battery/ac, dell_laptop, dell_wmi, dell_smm_hwmon | none | Drivers supported. **Owner reports the battery doesn't work** — most likely a worn-out 2013 battery (hardware), not a driver issue. Blank OS runs in "AC-only" mode: hides battery %, warns if unplugged, saves state often since a power cut means instant shutdown. Replacement battery: Dell 5737 / 6-cell "MR90Y" type. |
| Firmware/boot | Dell BIOS A12 (2019), **Legacy BIOS mode**, no Secure Boot, TPM unusable | — | — | USB image must boot in legacy (isolinux) mode — included |

## What this means for Blank OS
- **No custom drivers need writing.** Every part has a mature open-source Linux driver. Blank OS uses the Linux kernel as its hardware layer and keeps only these drivers.
- **Screen runs on the Intel chip; AI uses the CPU first.** The i7-4500U has AVX2, so llama.cpp runs well for its size. The Radeon 2GB can take part of a small model through Vulkan.
- **Realistic AI size on this laptop:** 1.5B–3B models feel responsive (roughly 6–12 words/sec). 7–8B models work but slowly (about 2–3 words/sec).
- **Default model:** Qwen 2.5 3B Instruct (Q4_K_M, about 2GB). Fallback for speed: Qwen 2.5 1.5B.
- **Voice:** whisper.cpp (base.en) for listening, Piper for a natural voice, openWakeWord for the wake phrase — all offline.

## Things to check on first boot
1. Webcam picture shows in the Blank OS camera view.
2. Radeon is detected by Vulkan (`vulkaninfo --summary`). If not, AI runs on CPU only — still works.
3. Wi‑Fi connects, sound plays, mic records, touchpad scrolls, brightness keys work.
