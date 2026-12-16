# Magcubic HY320 Pro

How to analyse and clean a Magcubic HY320 Pro (Allwinner H726, firmware `Projector_20260713.153921`). The scripts and the write-up are here so a person, or an AI agent, can repeat the work on their own unit.

Point an agent at [REPRODUCE.md](REPRODUCE.md) and tell it to follow **Rules for AI agents**. [ANALYSIS.md](ANALYSIS.md) is what that procedure found. `focusclimb.c` is the contrast autofocus program: it scores a camera frame and steps the focus motor. It does not use the factory chart.

This repository does not include a launcher. Bring your own home screen, and point the remote's keystone, Wi-Fi and Bluetooth keys at a system app you sign yourself. `sign-projector.sh` signs that APK with the public AOSP platform test key, which is what this firmware already trusts. The key is downloaded when missing and is not stored here.

Before you publish anything from your own unit, strip the device serial, MAC addresses, LAN addresses and account names.

## Netflix

This projector has no Widevine L1, so Netflix cannot play on the device itself.

The Widevine stack that is present comes up as Level 3 and stays there. `ro.boot.drmkey` is false, `liboemcrypto.so` is not on the device, and the HAL reports no trusted OS. Netflix's TV app then says the device is not compatible (error -13). The official phone app says the device is not supported.

Level 1 is a key written into the chip at the factory. Sideloading an app, or the cleaning steps in this repository, does not add it.

The stock firmware did not ship a Netflix player. It shipped a small remote helper (`com.android.nfx`) aimed at the phone app. That helper does not make the projector a certified Netflix device.

## Step by step

Do these in order. The commands, the checks, and the rules for an AI agent are in [REPRODUCE.md](REPRODUCE.md). Stop at the first mismatch.

1. **Set up the Pi.** Flash Kali, put your own SSH key on it, copy this repository to `~/hy320`, and run `setup-pi.sh` then `harden-pi.sh`. Log in again and cancel the firewall rollback timer. The projector stays unplugged until this is done. ([§1](REPRODUCE.md#1-set-up-the-pi))
2. **Take the projector off the internet.** Forget every saved Wi-Fi network. From here it only joins the Pi's lab network, which has no route out. ([§2](REPRODUCE.md#2-cut-the-projector-off-the-internet))
3. **Turn on ADB.** In About devices, press OK on Equipment model about 7 times, then turn on both USB debug and ADB debug. Connect the projector's USB-A port to the Pi with an A-to-A cable and accept the debugging prompt. ([§3](REPRODUCE.md#3-get-adb-on-the-projector))
4. **Audit, and change nothing.** Run `audit.sh`. Compare the chip, USB IDs, partitions, and packages with [ANALYSIS.md](ANALYSIS.md). If they differ, say so before any later step. ([§4](REPRODUCE.md#4-read-only-audit))
5. **Record what it tries to reach.** Run the sinkhole lab. Join the projector to `hy320-lab`, reboot it once on that network, open the vendor store once, then let it sit. `lab/report.sh` is the table of domains. Do not give it a path to the internet. ([§5](REPRODUCE.md#5-see-what-it-tries-to-reach-the-sinkhole-lab))
6. **Copy the firmware and scan it offline.** Pull the `super` partition with the throttled copy, then run `scan.sh` in the sandbox. Read `iocs.txt`, `domains.txt`, and the setuid programs. ([§6](REPRODUCE.md#6-copy-the-firmware-off-and-scan-it))
7. **Build the cleaned image, then write it in two stages.** `build-clean.sh` only writes files on the Pi. Dry-run `writeback.sh`. Write `vbmeta` alone, reboot, and confirm verification is off. Only then write the cleaned partitions and reboot again. Never use fastboot, and never reboot into the bootloader. ([§7](REPRODUCE.md#7-reflash-and-debloat))
8. **Disable the remaining packages.** Run `debloat.sh` as a dry run, read the list, then apply it. Install your own launcher and set it as the home app. Point the remote's angle, keystone, Wi-Fi, and Bluetooth keys at a system app you sign yourself (`sign-projector.sh`). ([§7e](REPRODUCE.md#7e-disable-the-rest-reversible))
9. **Check the result.** After a reboot, your launcher should be in front, the vendor launcher and Miracast should be disabled, and nothing should be listening on port 1234. `tvserver` should still be running. Do not connect to that port to test it. ([§7f](REPRODUCE.md#7f-check-the-result) and [§8](REPRODUCE.md#8-what-the-current-clean-image-also-changes))
10. **Focus the lens.** Build `focusclimb.c` on the Pi, put the binary at `/data/local/tmp/focusclimb`, and show a bright grid on the screen before running it. The program scores the camera frame and steps the motor. It refuses to move when the screen is dark. ([§8](REPRODUCE.md#8-what-the-current-clean-image-also-changes))

An agent can take one step per chat. Paste the matching prompt from the end of [REPRODUCE.md](REPRODUCE.md#prompts-to-paste-into-your-ai-agent).
