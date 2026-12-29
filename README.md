<img src="tv/icons/eclipse/130.png" alt="Eclipse" width="82" align="right">

# GFN for webOS

**Unofficial GeForce NOW client for LG TVs.** Stream games directly to the TV with your computer off. No HDMI cable or firmware change needed.

This community project builds on [GFNwebOS](https://github.com/Maurxp/GFNwebOS) and OpenNOW. It is independent of NVIDIA and LG. Check [NVIDIA’s service terms](https://www.nvidia.com/en-eu/geforce-now/terms-of-use/) and supported devices before using it.

## Will it work on my TV?

[Find your model in the 2018–2026 guide](docs/compatibility.md) or check the short list below.

| LG TV | Status |
| --- | --- |
| **OLED55C9** (2019) | **Tested in game** with player 1.4.4 at 1080p and 60 fps over Wi-Fi |
| Other C9 sizes, B9, E9, R9, W9, Z9 (2019) | Promising, untested |
| B8, C8, E8, G8, W8 (2018) | Promising, untested |
| Other webOS 4+ TVs | Check the [hardware exceptions](docs/compatibility.md#check-these-exceptions-first), especially 2019 UM models |
| webOS 3.x or earlier | Unsupported |

For 2020 and newer TVs, first check whether [LG offers the official app](https://www.lg.com/us/support/help-library/lg-tv-nvidia-geforce-now-compatible-tvs-CT10000018-20152438861512) for your model.

## Install and play

You’ll need an LG developer account, a GeForce NOW account and a controller. Connect your computer and TV to the same home network.

**Windows** — [Install the TV package with webOS Dev Manager](docs/setup.md#install-from-windows). You can extract it from the same ZIP.

### 1. Get the Mac installer

Use an **Apple silicon Mac** with **macOS 15+** and **Node.js 22+**.

[**Download GFN Installer**](https://github.com/jongstra/geforce-now-for-webos/releases/latest/download/GFN-Installer-macOS.zip) · [Release notes and checksum](https://github.com/jongstra/geforce-now-for-webos/releases/latest)

Unzip the file and open **GFN Installer**. The app is locally signed and has no Apple notarization. If you prefer, build it from source below.

<details>
<summary>Build from source</summary>

[Install the build tools](docs/build-tv.md#set-up-the-mac) once, then paste this into Terminal. Allow several minutes.

```sh
git clone --depth 1 https://github.com/jongstra/geforce-now-for-webos.git &&
cd geforce-now-for-webos &&
rustup toolchain install nightly-2026-10-08 --profile minimal --component rust-src &&
./scripts/build-tv.sh &&
./scripts/build-mac.sh &&
open "build/GFN Installer.app"
```

To reopen the installer, double-click `build/GFN Installer.app` in Finder.

</details>

### 2. Connect and install

1. **TV** — Install [Developer Mode](https://webostv.developer.lge.com/develop/getting-started/developer-mode-app) from LG Content Store or Apps. Sign in, enable **Dev Mode Status** and let the TV restart.
2. **TV** — Reopen Developer Mode, enable **Key Server** and leave the IP address and passphrase visible.
3. **Mac** — Allow local network access. Enter the TV’s IP address and six-character passphrase. Click **Connect**, check the TV details, pick an icon and click **Install and open**.
4. **TV** — Turn **Key Server** off. Leave **Dev Mode Status** on.

### 3. Start a game

In **GFN**, sign in with NVIDIA. Open **Controllers**, put your controller in pairing mode and select it. Choose **Settings → Picture → C9 preset → Balanced** for your first game.

Press **Red** on the LG remote during play to check resolution and frame rate. [Picture settings and Wi-Fi help](docs/wifi.md)

## Keep the app installed

Turn on **Settings → General → Renew on launch** in GFN. Each full start tries to extend Developer Mode silently. Highlight the setting to compare LG’s timer before and after. If LG must open Developer Mode, GFN asks at most once a week. Check **Remain Session** there and return with **Home**.

For long breaks, enable the optional **weekly Mac backup** or use **Extend** on the TV before time runs out. After expiry the next reboot removes Developer Mode apps. [Renewal options and recovery](docs/setup.md#keep-developer-mode-active)

[Connection help](docs/setup.md) · [Icons and updates](docs/setup.md#pick-a-home-icon) · [Credits and licenses](docs/build-tv.md#credits-and-licensing) · [Report a TV result](docs/compatibility.md#report-a-result)
