<img src="tv/icons/eclipse/130.png" alt="Eclipse" width="92" align="right">

# GFN C9 Test

An unofficial GeForce NOW client for the 2019 LG OLED C9. Games stream directly to the TV over Wi-Fi. An Apple silicon Mac handles installation and optional Developer Mode renewal.

This community project is independent of NVIDIA and LG. It uses LG Developer Mode and leaves the TV firmware unchanged.

**Test status** — A C9 running the 1.4.4 player showed 60 frames per second arriving and 60 displayed during a live 1080p60 H.265 session on Wi-Fi. This is one observation. Performance at higher resolutions and on other firmware needs more testing. All six 1.4.6 icon choices passed installation tests on a simulated TV. The player executables in each package match the 1.4.4 build tested on the C9.

## Build and install

1. On an Apple silicon Mac with macOS 15 or later, install Node.js 22 or later with npm, then follow [the TV build instructions](docs/build-tv.md). This creates six packages under `build/`.
2. Run `./scripts/build-mac.sh` from the repository root. The script prepares an isolated copy of LG's CLI, bundles all six choices and signs the app locally. Keep Node.js installed. For a local test, run `./Tests/test.sh` after building. The tests use loopback ports 9991 and 9922 and simulated credentials, Keychain and launch services.
3. On the TV, open [LG Developer Mode](https://webostv.developer.lge.com/develop/getting-started/developer-mode-app), sign in, enable Dev Mode Status and restart if prompted. Turn on Key Server. Leave your TV and Mac on the same trusted home network.
4. Open `build/GFN C9 Installer.app`. Allow local network access. Enter the private IPv4 address and six-character passphrase from the TV, then click **Connect**. Confirm that the reported model and software look right. Choose your TV Home icon and select **Install and open**. You can turn Key Server off after installation.
5. On the TV, sign in again using the NVIDIA login page. Check its domain before entering credentials. In **Controllers**, put your Xbox Bluetooth controller in pairing mode and select it. You may need to pair again after a cold start.

### Pick a Home icon

| | TV Home icon | Package for manual installation |
| --- | --- | --- |
| ![Eclipse](tv/icons/eclipse/80.png) | **Eclipse (default)** | `build/local.gfn.c9test_1.4.6_arm.ipk` |
| ![Green G](tv/icons/swirl/80.png) | Green G | `build/swirl/local.gfn.c9test_1.4.6_arm.ipk` |
| ![Sunset](tv/icons/sunset/80.png) | Sunset | `build/sunset/local.gfn.c9test_1.4.6_arm.ipk` |
| ![Orbit](tv/icons/orbit/80.png) | Orbit | `build/orbit/local.gfn.c9test_1.4.6_arm.ipk` |
| ![Folded G](tv/icons/fold/80.png) | Folded G | `build/fold/local.gfn.c9test_1.4.6_arm.ipk` |
| ![Racing](tv/icons/racing/80.png) | Racing | `build/racing/local.gfn.c9test_1.4.6_arm.ipk` |

Close any running game before updating. Select one design. All six packages share the app ID `local.gfn.c9test`, so you can update directly over 1.4.4 or 1.4.5. To switch icons, run the installer again and choose another design. The installer remembers your last successful choice on this Mac. The package version is 1.4.6. The player still reports 1.4.4.

The original **GFN webOS (dev)** installation has its own ID and data directory. Where detected, the installer offers to remove only `io.github.gfnwebos` version 0.2.0 after the TV accepts the launch request. Sign out of any old account first. Uninstalling an app can leave data outside its installation directory.

## Play over Wi-Fi

Start on **Balanced**. Read the [wireless test guide](docs/wifi.md) before changing several settings at once. The remote's red button toggles the stats.

Go to **Settings → Picture → C9 preset**. Changes apply when starting a new game session. The membership, title, server and TV can limit the available choices. The bitrate is a ceiling. All presets start with HDR off.

| Preset | Requested stream | Limit | Use |
| --- | --- | ---: | --- |
| Light | 1080p60 H.265 | 20 Mbps | Check whether less traffic helps |
| Balanced | 1080p60 H.265 | 30 Mbps | First run |
| Motion | 1080p120 H.265 | 40 Mbps | Compare responsiveness if eligible |
| Detail | 1440p60 H.265 | 40 Mbps | Sharper picture |
| Ultra | 4K60 H.265 | 50 Mbps | Highest resolution, potentially higher latency |
| Direct | 1080p60 H.264 | 30 Mbps | Request the NDL decoder, with Starfish fallback if it cannot open |

## What changes

The C9 changes were made on December 28–29, 2026. This repository applies [a source patch](tv/c9.patch) to [Maurxp/GFNwebOS v1.4.3](https://github.com/Maurxp/GFNwebOS/tree/v1.4.3), which builds on [duffpl/gfn-webos](https://github.com/duffpl/gfn-webos) and OpenNOW. The versions 1.4.4 through 1.4.6 identify this project’s builds.

- The upstream player already uses hardware decoding, even video timestamps, prompt controller input, and attempts to pause Wi-Fi Direct discovery and switch to Game mode. It tries to restore those settings on normal exit. Firmware support varies. If interrupted, check the TV's picture mode and Screen Share settings.
- This build reports discovery status, receive gaps, queue delays and audio underruns. It measures Starfish presentation at callback time, so callback processing delays no longer inflate that estimate.
- It reuses packet buffers, removes a full-frame diagnostic scan, throttles a progress check and avoids a redundant controller wakeup. During decoder stalls it requests a fresh keyframe and skips stale frames once it has a safe restart point.
- The 48 kHz stereo audio path keeps a rolling tail. A late burst can resume with less added silence. If queued audio exceeds 80 ms, the player retains the newest 40 ms to catch up. No small buffer can recreate sound that never arrived.
- The C9 presets avoid AV1. Automatic upstream updates, sandbox repair and an experimental Bluetooth recovery path are disabled. Rebuild to update.

## Developer Mode renewal and privacy

Renewal is optional. During review, choose **Renew Developer Mode weekly from this Mac**. Use **Renew only** to set it up without reinstalling. The helper first asks LG to extend the active session. Upon success, it stores the LG session token in the login Keychain and registers a per-user launch agent. This supports one TV per Mac user. The helper checks at login and daily at 12:15 local time, requesting another extension after seven days. It can retry when due. Keep this Mac online and logged in regularly.

The helper uses LG's online endpoint with the session token, following the [webOS Dev Manager renewal approach](https://github.com/webosbrew/dev-manager-desktop/blob/v1.99.22/src/app/info/renew-script/renew-script.sh.ts). Availability and continued renewal are not guaranteed. Verify the last success in the installer. If it fails, choose **Extend** on the TV while time remains. A session that has expired needs a new pairing and may require reinstallation.

- **Remember this TV in Keychain** is on by default. After a successful connection the Mac saves one private IP and passphrase together as protected data, separate from renewal. The next launch fills both fields. Changing the IP clears the filled passphrase. Replace the code if the TV rotates it. **Forget TV** removes both values. Turning off the checkbox also forgets the stored pair and disables future saving. Neither action stops renewal.
- The installer uses a private temporary directory for the TV connection and cleans up on normal completion, timeout or exit. The unofficial TV app saves NVIDIA sign-in data in files on the TV. Only install it on a trusted device. Sign out before giving the TV away.
- Reopen the installer for **Renew now** or **Turn off renewal**. Turn it off before deleting the installer. This removes its Keychain entry, helper and schedule. The files are under `~/Library/Application Support/GFNWebOSCompanion/` and `~/Library/LaunchAgents/local.gfnweboscompanion.renewal.plist`.
- Never post credentials, pairing details, personal logs or unredacted photos in an issue.

## Credits and licensing

GeForce NOW is a trademark of NVIDIA. The six launcher illustrations were generated for this community project and are included under the [MIT license](LICENSE). They are independent artwork. See [NVIDIA’s brand guidelines](https://www.nvidia.com/en-us/about-nvidia/legal-info/logo-brand-usage/).

The original Mac helper, scripts, tests and documentation are [MIT licensed](LICENSE), except for the [LG CLI material](scripts/tools/NOTICE.md). The TV patch and resulting client follow the upstream [GPL-3.0-or-later license](tv/COPYING). Modified files under the vendored OpenNOW directory also retain [OpenNOW's MIT notice](tv/OpenNOW-LICENSE). Upstream third-party licenses are bundled in the TV package.
