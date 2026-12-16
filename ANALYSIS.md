# Magcubic HY320 Pro: what's inside, what it phones home to, and how to clean it

A hands-on look at a budget Android 14 projector (sold as Magcubic / "Magiccubic" HY320 Pro): how to get ADB on it,
what the firmware contains, what it tries to reach on the internet, and how it was debloated and reflashed.

*Status: analysis, reflash and debloat done on one unit (firmware `Projector_20260713.153921`). The display debug shell that listened on TCP 1234 is closed. `tvserver` itself still runs. The check is at the end of this file.*

Want to do this yourself, or have an AI agent do it for you? See [REPRODUCE.md](REPRODUCE.md). It has the exact
steps, safety rules for agents and ready-to-paste prompts.

## Netflix

This projector has no Widevine L1, so Netflix cannot play on the device itself.

The Widevine library on the device comes up as Level 3 only. `ro.boot.drmkey` is false, `liboemcrypto.so` is absent, and the HAL reports no trusted OS. The official TV app (`com.netflix.ninja`) shows that the device is not compatible (error -13). The official phone app (`com.netflix.mediaclient`) shows that the device is not supported.

Level 1 keys are written into the chip at the factory. No sideload and no reflash adds them. The stock image did not include a Netflix player. It included an accessibility helper (`com.android.nfx`) aimed at the phone app, and that helper does not make the projector a certified Netflix device.

## The device

| | |
|---|---|
| Sold as | Magcubic HY320 Pro, "Android 14" |
| Reports itself as | Rockchip `rk3566_rgo` (model, fingerprint, USB product string) |
| Actually is | Allwinner H726 (`sun50iw15p1`, codename "hermes"), USB vendor ID `1f3a` (Allwinner) |
| CPU mode | 32-bit userspace (`armeabi-v7a`) |
| RAM / storage | 1 GB (970 MB usable, `low_ram` set) / 8 GB eMMC |
| Build | `user` build, UI version `Projector_20260713.153921` |
| Launcher | vendor home `com.htc.magcubicos` |

The box lies about its identity: the build fingerprint and model claim a Rockchip RK3566 reference board, while the
hardware, kernel and USB IDs are Allwinner. The spec sheet for the original HY320 lists an H713 and Android 11; this
unit is a newer revision.

## Getting ADB

The vendor Settings app hides Android's developer options and has no "Build number" row. Instead:

1. Settings > Other settings > System information > **About devices**.
2. Highlight **Equipment model** and press OK on the remote about 7 times. A **Developer mode** entry appears.
3. In Developer mode, turn on **both**:
   - **USB debug**: switches the USB-A port into device mode (it shows up as MTP at first).
   - **ADB debug**: actually starts `adbd`. Without it the host only sees MTP.
4. Connect the projector's USB-A port to a computer with a **USB-A to USB-A** cable and accept the ADB prompt.

ADB over the network (port 5555) is also opened once ADB debug is on.

## Security posture out of the box

Findings from a read-only audit over ADB (no root):

- **The whole eMMC is world-writable.** `/dev/block/mmcblk0` is `rw-rw-rw-`, so any app or the ADB shell can read
  and overwrite every partition, including the bootloader area, without root. The `by-name` links are root-only, but
  the raw disk isn't.
- **SELinux is permissive** on a `user` build, so it enforces nothing.
- **Verified boot is off.** The device reports AVB state *orange* with `ro.boot.flash.locked=0` (unlocked).
- **The system is signed with Google's public test key.** The build calls itself `release-keys`, but the platform
  certificate (the vendor launcher and other system-uid apps carry it) is AOSP's published test certificate:
  `CN=Android, OU=Android, O=Android, L=Mountain View`, SHA-256 `C8:A2:E9:BC:CF:59:7C:2F:B6:DC:66:BE:E2:93:FC:13:F2:FC:47:EC:77:BC:6B:2B:0D:52:C1:1F:51:19:2A:B8`.
  Its private key ships in the AOSP source tree, so anyone can sign an app with it. Such an app can ask to run as
  the `system` user, and this projector will grant that on an ordinary install, giving it the run of the device.
  Re-signing the firmware with private keys is the only fix, and that isn't practical for an owner.
- **A setuid-root helper ships in the system image:** `/system/xbin/hotacksu`. From the ADB shell it fails with
  "setgid failed", but it's a root backdoor waiting for the right caller. "Hotack" is a name that shows up in
  reports on adware and proxy SDKs in cheap Android TV boxes.
- **A fake Google Play Store.** The package `com.android.vending` here is not Google's: it's an app called
  *Tubesky* (`/product/priv-app/Tubesky`), signed with the vendor's own key, and it holds `INSTALL_PACKAGES`, so it
  can install apps silently.
- **Vendor app store and OTA updater run all the time** (`com.hy.storeos`, `com.hy.hyotaupdate`), both able to
  install software.
- **A Huawei near-field / casting service** (`com.huawei.connection`) runs inside the vendor's cast app
  `com.android.toofifi` (APK `HanYingH713TVApp_HY`, by mphotool). The same app does AirPlay, DLNA and Miracast.
- **The cast app records the screen from boot.** A `LicenseCheckService` starts it at every boot, and it immediately
  asks Android for a screen capture (`RecordScreenPermissionActivity`). Because it runs as the `system` user, the
  capture is granted with no prompt: `dumpsys media_projection` shows `com.android.toofifi` holding an active
  `TYPE_SCREEN_CAPTURE` whether or not anyone is casting. The sinkhole runs saw nothing leave the device, but it
  is a standing screen capture held by a networked app with a dozen open ports.
- **Lots of listening ports on the LAN**, open to anyone on the same network:

  | Who | TCP ports |
  |---|---|
  | root | 1234 |
  | cast apps (AirPlay / DLNA receivers) | 9528, 32017–32019, 55556 |
  | system | 7889, 7890, 8890, 10008, 10012, 10013 |
  | adbd (when ADB debug is on) | 5555 |

  plus a long list of UDP listeners.
- **Google Play services are present but there's no Cast receiver** (`mediashell`), so "Chromecast built-in" isn't
  possible on this firmware. Casting is done by the vendor's own AirPlay/DLNA/Miracast apps.

## How the analysis was done safely

The projector was treated as hostile from the start.

- **It never touched a personal computer.** A Raspberry Pi 3B running Kali Linux was the only USB host. The Pi sits
  on the home network and is driven over SSH; the projector hangs off it on the USB-A to USB-A cable.
- **The projector had no internet.** Its saved Wi-Fi network was deleted. For traffic analysis it joined a Wi-Fi
  network the Pi creates itself (see below), which goes nowhere.
- **The Pi was locked down against the projector** ([`harden-pi.sh`](harden-pi.sh)):
  - A USB gate: every new USB interface starts switched off, and a small udev helper turns on only the ADB
    interface for anything on the projector's port or with an Allwinner/Rockchip ID. If the projector tried to pose as
    a keyboard, a disk or a network card, the Pi wouldn't load a driver for it. This was tested on the real device
    and with simulated keyboards, disks, network cards and spoofed vendor IDs.
  - No console password login (SSH keys only), so even a keyboard that got through couldn't log in.
  - SSH accepted only from the home network interface, never from the projector's network.
  - Everything that reads projector data runs as its own unprivileged user. The traffic catcher drops privileges and
    caps open connections. The firmware scan runs in a systemd sandbox with no network, a read-only OS, no access to
    home directories and a memory cap. Firmware images are never mounted in the kernel: they're unpacked by
    user-space tools (`debugfs`, `fsck.erofs`), so a booby-trapped filesystem can at worst crash a tool.
  - After copying the firmware off, the Pi was checked for anything planted (changed files, services, cron,
    sudoers, preload hooks, unknown root processes, outbound connections). Nothing was found.

## What it tries to reach

Method ([`lab/`](lab/)): the Pi runs an open Wi-Fi network on its spare radio. A DNS server answers **every** name
with the Pi's own address and logs the question, so the projector believes it's online. All TCP is redirected to a
small catcher that records the original destination, the TLS server name (SNI) or HTTP `Host`, then hangs up. Nothing
is ever forwarded to the internet, and everything else is logged and dropped. A packet capture runs alongside.

The catcher also answers Android's connectivity check, so the projector believes it's online. For TLS it offers a
self-signed certificate: an app that accepts it doesn't check certificates, and its request gets logged.

The full step-by-step, including Pi setup, commands and how to read the logs, is in [REPRODUCE.md](REPRODUCE.md).

First ~15 minutes on the network, including one reboot, with no user interaction:

| Destination | Protocol | Count | What it is |
|---|---|---|---|
| `www.google.cn` | HTTP `GET /generate_204`, HTTPS | 21 lookups | connectivity check (China-region default) |
| `appstore.hanychx.com` | HTTPS | 11 | vendor app store backend |
| `www.google.com` | HTTP `GET /gen_204` | 4 | connectivity check |
| `play.googleapis.com` | HTTP `GET /generate_204` | 2 | connectivity check (Google Play services) |
| `time.android.com` | NTP | 2 | time (Google) |
| `ntp.ntsc.ac.cn` | NTP | 2 | time (Chinese national time service) |
| `ntp.aliyun.com` | NTP | 2 | time (Alibaba Cloud) |
| broadcast | UDP 5684 (CoAP over DTLS) | repeatedly | device discovery. 5684 is the port Huawei's HiLink / "nearby" stack uses, which matches the Huawei service found on the device |
| broadcast | UDP 5353 (mDNS) | repeatedly | local service discovery (cast receivers advertising themselves) |

So far:
- **No connections to hard-coded IP addresses.** Everything went through DNS.
- **No known malware or proxy domains.**
- **Certificates are checked.** Both the vendor store and Google's HTTPS check rejected the lab's fake certificate.
  That's good: it means their traffic can't be read or tampered with on the network.

The silent-installer risk is in what the store and updater are *allowed* to do (install apps without asking), not in
anything seen on the wire yet.

See [Debloat and reflash](#debloat-and-reflash) for the same test after cleaning.

## Firmware scan

The 2 GB `super` partition was copied off the raw disk over ADB (every 2 MB piece checked against a SHA-256 computed
on the projector) and unpacked into `system` (2,909 files), `vendor` (802), `product`, `vendor_dlkm` (74) and
`system_dlkm`. There is no `system_ext` partition. [`scan.sh`](scan.sh) searches every file and every app's code for
known-bad names and addresses from public reports on Android TV box malware (BadBox, Vo1d, "hotack",
residential-proxy SDKs), lists every host name embedded in apps and programs, every service the init scripts start,
and programs that aren't part of stock Android.

Raw result: 48 files matched a known-bad name, 3,054 distinct host names, 123 init services, 134 programs outside the
stock list. After reading the matches by hand:

### Who "hotack" is

The kernel modules were built under `/home/hotack/workspace/Allwinner/726...`, and the name runs through the vendor's
own apps, system properties (`persist.hotack.*`, `hotack.sensor.*`, `hotack.update.running`) and factory test tools.
**Hotack is the ODM (the firmware maker), not a third-party SDK** smuggled in. Its name appearing in malware reports
on other boxes reflects the same maker's firmware, not a separate infection.

### Findings that matter

- **Modified ADB daemon with a root switch.** The `adbd` in the ADB APEX isn't stock: it reads a vendor property,
  `hotack.adb.root`, next to the normal ADB settings. On a stock `user` build `adbd` can never run as root; this
  property appears to be a vendor override. With SELinux permissive, property restrictions aren't enforced either.
  *(Not yet tested on the device.)*
- **The setuid-root `hotacksu` is baked into the build's permission table.** The path `system/xbin/hotacksu` appears
  in `libcutils` (the table Android uses to give files their owner and mode at build time), in the ADB file-sync
  library and in `mkfs.erofs`. So it's a deliberate part of the build, not something dropped in later. In the image
  it is owned by root, group `shell`, mode `6755` (setuid and setgid). It's 5,788 bytes, SHA-256
  `eaa3af208ee0ec0a4d84bd13943cf15fb0f1f271936c6d18a54f2667eabba589`.
- **Only one setuid-root program.** Reading file modes straight from the filesystem metadata finds just two
  setuid/setgid files: `hotacksu` (root) and `clatd` (setuid to the unprivileged `clat` user, which is stock
  Android).
- **`wletd`: a root plugin loader.** A small vendor daemon started at every boot as **root** with
  `SYS_MODULE` (load kernel modules), `NET_ADMIN`, `NET_RAW`, `SYS_NICE` and `BLOCK_SUSPEND`. It listens on a local
  socket (`/data/misc/wletd/socket`) and, on command, loads and unloads "vendor implement plugins" (shared libraries)
  into itself. `wletc` is its command-line client. Whatever can reach that socket can have code run as root with
  module-loading rights. Its purpose isn't documented anywhere; the name suggests Wi-Fi/Bluetooth ("wl") support.
  It's a strong candidate for removal or for disabling at boot.
- **`qw`: an unexplained root daemon.** `/system/bin/qw --daemon` is started by init at every boot as root, in
  `class core` (the earliest, always-on class), and is running on the device. It's a 390 KB **statically linked,
  stripped** ARM binary built for Android 14 (SHA-256
  `e9a7374865f1828cd4ea59563b40e5e63546ff022472340301652eb0740b4ed9`). That alone is unusual: stock Android
  system programs are dynamically linked. Its strings include root-shell, daemon/watchdog and port-related wording.
  The same file name, `qw`, appears in public reports on backdoored Android projectors and TV boxes. Nothing in the
  firmware documents what it does.
- **Something running as root listened on TCP port 1234 on every network interface.** It was the display stack's
  debug shell, inside `/vendor/bin/hw/tvserver`. That shell is now closed. Detail is at the end of this file.
- **Boot scripts that run package commands.** Three vendor shell scripts run once at every boot:
  - `preinstall` installs APKs (including split "XAPK" bundles) through package-manager sessions, so it could
    reinstall apps you removed.
  - `appsdisable` and `gmsopt` query and toggle app components and change settings, presumably to trim Google
    services on a low-RAM device.
- **Root debug/automation hooks behind properties.** Some services start only when a property is set: a root
  `monkey_service` (Android's UI automation tool, which can drive the whole UI), `dbgserver`, `systemmonitor` and the
  Allwinner factory test `dragonservice`. With SELinux permissive, property restrictions aren't enforced, so these are
  latent rather than active.
- **`vohci`: virtual Bluetooth.** A root daemon that creates a virtual Bluetooth controller with an audio loopback
  device (`snd-aloop`, "VoHCILoopback") at boot. Its capabilities are more limited, and it looks like support for the
  Bluetooth remote's voice/audio path. Low risk, noted for completeness.
- **`CloseDialog.apk` is a privileged system app with a log uploader.** Despite the name (`com.htc.closedialog`), it
  runs with the **system user ID** (`android.uid.system`), starts at boot, and requests `RECORD_AUDIO`, `INTERNET`,
  `REBOOT`, `MOUNT_UNMOUNT_FILESYSTEMS`, storage, Bluetooth and a voice-assistant SDK permission. It reads the device
  serial and runs shell commands. Decompiling it showed its `store-api.aodintech.com` endpoints (`report`,
  `upload/create`, `upload/chunk`) are used only by a **bug-report screen** that zips logs and uploads them. That's
  user-triggered, not covert. The app's own code never records audio; the microphone permission is unused or meant
  for the voice SDK. Verdict: over-privileged and sends logs to the vendor when asked to, but no hidden collection
  was found.
- **The setup wizard links the vendor's privacy policy** at `faq.aodintech.com`, which ties `aodintech` to the
  vendor's own services.

### Servers built into the vendor apps

Out of 3,054 host names (mostly Google, Android and library noise), these are the vendor and analytics endpoints, with
the app that contains each:

| Host | Found in | What it is |
|---|---|---|
| `appstore.hanychx.com` | home launcher (`HY_MagcubicOS`), vendor store (`HY_StoreOs_QZ`) | vendor app store; **seen live** in the lab |
| `ota.hanychx.com` | vendor updater (`HY_OtaUpdate_QZ`), vendor store | vendor OTA / app updates |
| `api.bigbigcloud.cn`, `ws.bigbigcloud.cn` | `Update.apk` (a system priv-app) | a **second, separate update channel** (API plus WebSocket) |
| `mtjsocket.baidu.com`, `hmma.baidu.com`, `dxp.baidu.com` | home launcher (`HY_MagcubicOS`) | **Baidu Mobile Statistics** (analytics/telemetry SDK) inside the launcher |
| `store-api.aodintech.com` | `CloseDialog.apk` | vendor store API with upload endpoints (see above) |
| `faq.aodintech.com` | setup wizard | vendor privacy policy |
| `server.mphotool.com`, `server2.mphotool.com` | projector app (`HanYingH713TVApp_HY`, i.e. `com.android.toofifi`), USB cast server | the casting/mirroring apps' backend |
| `at.utbocpedoau.cn` | office suite (`HtcOfficeSuite`) | random-looking name; unexplained |
| `qqmusic.qq.com` | music player (`HTC_Music`) | Tencent music links |

Of these, only `appstore.hanychx.com` was contacted in the first lab runs. The launcher's Baidu analytics and the
second update channel stayed quiet while the projector idled. They may only fire on use or on a timer; the longer
lab run will tell. Replacing the launcher and removing the store, both updaters and the office suite takes all of
them out regardless.

### False positives (for anyone rerunning the scan)

Short patterns like `soax` and `illumina` match inside fonts, an office suite's tables, and Android framework names
(`IlluminationDrawable`). `writesn` matches `WriteSnapshot` and `doWritesNetwork`. Base64 blobs in Google Play
services and the fake Play Store also match by chance. None of these are findings.

Practical note: the projector's USB link drops every few seconds under sustained reads and is fine when idle. Copying
in small pieces with a pause between them ([`dumpraw.sh`](dumpraw.sh) `CH=32 PAUSE=1`) got it through.

## Debloat and reflash

No fastboot, no root, no vendor flashing tool. Because the raw eMMC is writable by the ADB shell, the cleaned firmware
was written straight onto the disk, **only the 4 KB blocks that changed** (about 160 KB in total).

### How

1. **Build cleaned copies** of the `product` and `system` partitions from the copied firmware
   ([`build-clean.sh`](build-clean.sh)). It only uses `debugfs` deletions and file replacements, keeps every
   replaced file's owner, mode and SELinux label, and checks the result with `e2fsck`.
2. **List the changed blocks** and map them through the `super` partition's extent table to raw-disk offsets
   ([`blockdiff.py`](blockdiff.py), [`lpunpack.py`](lpunpack.py) `--map`).
3. **Check before writing** ([`writeback.sh`](writeback.sh)): every target range on the device must hash to exactly
   the bytes the original image has there, which proves the offsets are right. Then each range is written and read
   back.
4. **Verified boot.** dm-verity is enforcing on this unit, so changed partitions would be rejected. The bootloader is
   unlocked (state *orange*), though, so it accepts a `vbmeta` whose header flags say "hashtree and verification
   disabled", the same change `fastboot --disable-verity --disable-verification` makes. To limit the risk, that
   4 KB write went on its own first. After a reboot, `ro.boot.veritymode` read `disabled`, and only then were the
   partition blocks written.

### What changed

**Deleted from the firmware:**

| What | Why |
|---|---|
| `/system/xbin/hotacksu` | setuid-root helper |
| `/system/bin/qw` and its `qw.rc` | unexplained static root daemon |
| vendor app store (`HY_StoreOs_QZ`) | silent installer, contacts `appstore.hanychx.com` |
| vendor OTA updater (`HY_OtaUpdate_QZ`) | can install/replace software, contacts `ota.hanychx.com` |
| fake Play Store (`Tubesky`, as `com.android.vending`) | holds `INSTALL_PACKAGES` |
| factory test apps (`HYK_TEST`, `HYK_TEST_PCBA`) | 90 MB, not for end users |
| office suite (`HtcOfficeSuite`) | 111 MB, contains an unexplained `.cn` host |

The vendor store had also installed an update of itself into `/data`, which outlived the system copy. It was
removed separately.

**Blocked in `/system/etc/hosts`** (resolve to nowhere, for every app): the vendor store, OTA and second-update
hosts, Baidu Mobile Statistics, the cast apps' backend, the vendor's `aodintech.com` hosts, and the unexplained
office-suite host (16 names).

**The cast app was switched off for the first clean, then brought back only as the AirPlay starter.** Android 14
doesn't let the ADB shell disable a system app that runs as the `system` user, so the vendor's own root boot script
`appsdisable` was rewritten (not appended). The first version disabled `com.android.toofifi` at every boot, which
removed the Huawei discovery and projection services, the boot-time screen capture, and the six TCP and twelve UDP
listeners. HDMI input kept working: the vendor launcher's HDMI tile opens `com.softwinner.awlivetv`, which uses
Allwinner's `com.softwinner.vis` TV input service. Neither one references the cast app.

The current script leaves toofifi enabled, because that process is what starts the AirPlay receiver
(`com.mphotool.airplay`). It still disables the vendor launcher, the first-run wizard and
`com.softwinner.miracastReceiver`, sets `wifi_display_on` to 0, denies `PROJECT_MEDIA` for toofifi, starts
toofifi's license service, and sends Home. The `PROJECT_MEDIA` deny does not by itself clear a capture session:
`dumpsys media_projection` can still show toofifi holding one. DLNA, USB cast and the other separate cast receivers
stay disabled. Miracast stays off.

**Your launcher at boot.** Setting a new home app (`cmd role`, or `persist.sys.homePackage`) isn't enough on this
firmware. The vendor launcher (`com.htc.magcubicos`) is *direct-boot aware*, so Android starts it before the user
profile unlocks, when a normal launcher isn't eligible yet, and then never swaps it out. The boot script disables
that launcher at every boot, including after a factory reset of `/data`, and then sends one Home intent. A factory
reset still removes apps installed into `/data`, so a sideloaded launcher has to be installed again. Point
the keystone, Wi-Fi and Bluetooth keys at your own system app before the vendor launcher is turned off.

**Disabled (reversible, [`debloat.sh`](debloat.sh)):**
- the second updater (`com.softwinner.update`, the `bigbigcloud.cn` channel)
- the over-privileged `CloseDialog`, the vendor task killer and screensaver
- Netflix accessibility shim, Google voice search and screensaver
- music player and effects
- the separate cast receiver apps: DLNA, USB cast, Miracast, screen mirroring. `debloat.sh` also disables AirPlay;
  the boot script turns `com.mphotool.airplay` back on, because that is the receiver toofifi starts

**Kept:** HDMI input (`com.softwinner.awlivetv` / `com.softwinner.vis`), the Bluetooth remote service, Google Play
services and YouTube. A custom launcher replaced the vendor one as the home screen. Keystone and the remote's
settings keys are handled by your own system app, not by the vendor launcher.

### Result

| | Stock | Cleaned |
|---|---|---|
| Listening TCP ports | 13 (cast receivers, the cast app, ADB) | 1 on the first clean (port 1234, see below). That port is closed on the current image. AirPlay's listeners return because toofifi is enabled again |
| Listening UDP ports (fixed) | many | mDNS only |
| Setuid-root programs | 1 | 0 |
| Root daemons of unknown purpose | `qw` | none started |
| App installers able to act silently | 3 (store, OTA, fake Play Store) | 0 |
| Apps holding a screen capture | 1 (the cast app, from boot) | 0 on the first clean, while toofifi was disabled. On the current image toofifi is enabled for AirPlay, `PROJECT_MEDIA` is denied, and a capture session can still be present |
| Packages | 129 (1 disabled) | 125, including the new launcher (16 disabled) |
| Free RAM at idle | about 250 MB | about 325 MB |

**Traffic after cleaning.** The same sinkhole test, about 10 minutes idle on the lab network:

| | Stock | Cleaned |
|---|---|---|
| Vendor app store (`appstore.hanychx.com`) | 11 TLS connections | none |
| Huawei discovery broadcasts (UDP 5684) | repeated | none |
| mDNS service advertising (UDP 5353) | repeated | none |
| Connections to hard-coded IPs | none | none |
| Left | | Android's connectivity checks (`generate_204`) and time sync |

The firmware also points time sync at two Chinese servers (`ntp.ntsc.ac.cn`, `ntp.aliyun.com`) and the connectivity
check at `google.cn`. Both are ordinary global settings, so they were changed over ADB to Google's standard servers:

```
settings put global ntp_server time.android.com
settings put global captive_portal_http_url http://connectivitycheck.gstatic.com/generate_204
settings put global captive_portal_https_url https://www.google.com/generate_204
```

**The root listener on TCP port 1234 is the display debug shell inside `tvserver`.** A shell user still cannot see a
root process's open files, so one boot recorded them from the existing root boot script and did not connect to the
port. The socket inode belonged to `/vendor/bin/hw/tvserver` (uid 0, parent init). That program does not import
`listen` itself. The process maps `/vendor/lib/libvideo.so`, which calls `dp_shell_telnet_start` in
`/vendor/lib/lib_dp_shell.so`. That library is the only mapped file that imports `socket`, `bind`, `listen` and
`accept`. Its data section holds the default port 1234, and nothing else in the firmware calls
`dp_shell_telnet_set_port`.

The library is a small telnet-style command shell from CF-Vision, built Dec 9 2025. On a connection it asks for a
password and then takes local commands (`help`, a command list, `clear`). It does not import `connect`, so this
listener does not open an outbound connection. The process's other socket is an unnamed Unix datagram socket, not a
second TCP port. The live socket's listen backlog is 5.

Earlier negatives still stand: not `adbd`, not `qw` (the port stayed after it was removed), not `wletd`, and not the
NFS stack. No init script names the port because the display library opens it itself.

The enable byte in that library's data is now 0, which is the library's own off switch: `dp_shell_telnet_start`
returns without opening a socket. `build-clean.sh` writes that byte only when the 16 bytes at file offset `0x2bfc`
still match, and it refuses to patch if they have moved. After the reboot that carried the change, nothing was
listening on port 1234 and `tvserver` was still running, with the custom launcher in front. `tvserver` stays because
init starts it as the display service. It was never launched by the boot script.

### Added on later writes of the same image

The first-clean table above is the unit before these. [`build-clean.sh`](build-clean.sh) now applies them in the
same build, and [`REPRODUCE.md`](REPRODUCE.md) section 8 is how to repeat them.

**Play Store.** The fake store is still deleted. An optional `PLAY_APK` adds the universal Android TV
`com.android.vending` 53.4.17-31 (85,093,288 bytes, file SHA-256
`350d52f952d15e5814edb39423eba1988f950ed30727f26e0d0beb2731b8e0af`, signer Google Inc.) as
`/product/priv-app/Phonesky/Phonesky.apk`. The product image already allowlists that package. The script refuses any
other file. It has not been signed into.

**Camera library.** `com.hysd.vafocus` loads `/product/app/tpjz_allwinner/lib/arm/libduRYXtp.so`. That library asks
for frames with a 68-byte `v4l2_buffer`. This kernel's is 80 bytes, so the grab is rejected and autofocus sees an
empty frame. The clean image updates eight sites in the library: the three request sizes, the length and
mmap-offset loads, and the two stores of the memory type. A library that is already updated is left alone. After
the write, the running file at offset `0x3242c` reads `cc f2 50 08`. A focus pass sees contrast and the lens
moves. It then takes the failure exit `NearStatus_noCamImg`.

The same exit, under the name `Check_noCamImg`, is what a factory calibration hits. Both functions only clear the
result and log; the matcher is what decides to call them. With the picture reset to a rectangle (all four corners
0) and zoom at 0, the matcher opened `/dev/video0` at 640×480, measured the marker spacing at 23 pixels, and
locked a single marker. The camera profile's design spacing is 30. The factory screen also asks for 1.7 m. The
camera is mounted on the projector, so that distance is not what changes the spacing, and it is not required to
focus. One marker is not a grid, so nothing was saved. `PoCamX`, `PoCamY`, `JbCamX`, `JbCamY` and `GsInitXYZ`
were still the empty value afterwards. Those keys were not invented. `GsInitXYZ` has its own rule, X<Z, Y<Z and
Z>0. A negative Z is refused, and that refusal is separate from the chart match.

**Contrast focus.** The lens motor is `/sys/devices/platform/motor_ctr/motor_ctrl`. The middle number is the
position. Writing `256+n` moves one way and `512+n` the other, at most 18 steps per write.
[`focusclimb.c`](focusclimb.c) scores edges in a `/dev/video0` frame and stays on the sharper step. The projector
app's Auto focus screen draws a grid and runs it. Measured on a white grid: step 385 scored 489, 18 steps one way
scored 463, 18 the other way scored 424, and the return to 385 scored 488. A dark screen scores a mean near 0 and
the program does not move. The commands are in [`REPRODUCE.md`](REPRODUCE.md) section 8.

**Keystone.** `persist.sys.tpryauto` plus the broadcast `android.intent.hotack_keystone` (extras `ratio` and
`keystone`, both 1) is the tilt sensor only: both top corners move by the same amount. That path was tested; the
display service logged `keystoneSetCoordinates`. Camera four-corner correction is `persist.sys.tpryxcrt`, and it
does not run while the screen map is missing. While tilt keystone is on, the window manager postpones autofocus
until the angle updates stop. `persist.sys.focusupdn=1` also forces the focus routine to skip camera keystone, so
a saved map still needs that property at 0 and `tpryxcrt` at 1 before the corners will follow the camera.

## Tools

All in this folder; each script explains itself at the top.

| Script | What it does |
|---|---|
| [`audit.sh`](audit.sh) | read-only report over ADB: packages, permissions, listeners, properties |
| [`debloat.sh`](debloat.sh) | disables packages by tier from [`packages.txt`](packages.txt); dry run by default, logged and undoable |
| [`gpt.py`](gpt.py) | reads the partition table from a raw disk image |
| [`dumpraw.sh`](dumpraw.sh) | copies partitions straight off the world-readable raw disk, verified and resumable |
| [`lpunpack.py`](lpunpack.py) | splits a raw `super` image into its logical partitions |
| [`clean.sh`](clean.sh) | deletes files from a copy of an ext4 partition image and checks the result |
| [`build-clean.sh`](build-clean.sh) | builds the cleaned partitions, hosts blocklist, boot-script change and vbmeta |
| [`blockdiff.py`](blockdiff.py) | lists the changed 4 KB blocks as raw-disk writes |
| [`writeback.sh`](writeback.sh) | writes those blocks over ADB after checking every target; dry run by default |
| [`scan.sh`](scan.sh) | offline firmware scan (see above) |
| [`setup-pi.sh`](setup-pi.sh) | first-time setup of the analysis Pi: tools, key-only SSH, firewall |
| [`harden-pi.sh`](harden-pi.sh) | locks the analysis Pi against the device under test |
| [`lab/lab.sh`](lab/lab.sh) | the sinkhole Wi-Fi network |
| [`lab/catcher.py`](lab/catcher.py) | logs every TCP connection; answers HTTP; tests TLS certificate checking |
| [`lab/report.sh`](lab/report.sh) | summarises a lab run |
