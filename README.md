# Magcubic HY320 Pro

How to analyse and clean a Magcubic HY320 Pro (Allwinner H726, firmware `Projector_20260713.153921`). The scripts and the write-up are here so a person, or an AI agent, can repeat the work on their own unit.

Point an agent at [REPRODUCE.md](REPRODUCE.md) and tell it to follow **Rules for AI agents**. [ANALYSIS.md](ANALYSIS.md) is what that procedure found. `focusclimb.c` is the contrast autofocus program: it scores a camera frame and steps the focus motor. It does not use the factory chart.

This repository does not include a launcher. Bring your own home screen, and point the remote's keystone, Wi-Fi and Bluetooth keys at a system app you sign yourself. `sign-projector.sh` signs that APK with the public AOSP platform test key, which is what this firmware already trusts. The key is downloaded when missing and is not stored here.

Before you publish anything from your own unit, strip the device serial, MAC addresses, LAN addresses and account names.
