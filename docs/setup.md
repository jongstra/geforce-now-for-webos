# Installation and maintenance

[Start here](../README.md#install-and-play) · [Renewal](#keep-developer-mode-active) · [Icons](#pick-a-home-icon) · [Privacy](#what-gets-saved)

## Install with webOS Dev Manager

Use this route on **Windows, Linux or Mac**. You only need the computer for setup and updates. You can enable **Renew on launch** on the TV. The optional weekly Mac backup requires GFN Installer.

1. [Download GFN-webOS.ipk](https://github.com/jongstra/geforce-now-for-webos/releases/latest/download/GFN-webOS.ipk) and leave it unopened. This package uses the **Ribbon** icon.
2. Install [webOS Dev Manager](https://github.com/webosbrew/dev-manager-desktop#download) for your computer. On Windows 10 or later, choose the x64 MSI for most PCs. On Debian or Ubuntu, use the matching `.deb`. Other Linux distributions can use the AppImage. On macOS, use the universal DMG.
3. Connect the computer and TV to the same home network. On the TV, install **Developer Mode** from LG Apps, sign in, enable **Dev Mode Status** and let the TV restart. Reopen Developer Mode and enable **Key Server**.
4. In Dev Manager, add the TV using **Developer Mode**. Enter the TV’s IP address and passphrase. Under **Apps → Install**, select the downloaded `.ipk`.
5. Turn off **Key Server** and leave **Dev Mode Status** on. Open **GFN** on the TV, [start a game](../README.md#3-start-a-game) and [set up renewal](#keep-developer-mode-active).

## Troubleshooting

- **Check the network.** Use the same trusted home network. Guest Wi-Fi can prevent devices from talking to each other. On the Mac, allow the installer under **System Settings → Privacy & Security → Local Network**.
- **If Connect fails before the passphrase check**, keep the passphrase as it is. Check the IP and switch Key Server off and on. Leave Dev Mode Status on. If macOS specifically reports blocked access even though GFN Installer is enabled, switch its Local Network entry off and on and retry.
- **Check the TV.** Open [Developer Mode](https://webostv.developer.lge.com/develop/getting-started/developer-mode-app). Leave **Dev Mode Status** on. Turn **Key Server** on for pairing. Enter the TV’s current IPv4 address and six-character passphrase exactly, including capital letters. A saved code can become outdated.
- **Connect again** if ten minutes have passed since you connected and you are still on the review screen. That timeout only closes the Mac connection. It does not expire the TV’s Developer Mode session.
- **If the app installs but closes immediately**, check [model exceptions](compatibility.md#check-these-exceptions-first). An installation can succeed even when the TV cannot open the decoder.

### Controller missing?

In **GFN → Controllers**, use the TV remote to select your Xbox controller. **Reconnect** and **Pair again** for saved Xbox controllers are available from GFN 1.4.12.

- **First time on this TV** — Hold the small **Pair** button on the top edge of the controller until the Xbox logo flashes rapidly. Select the controller under **Nearby**.
- **Already listed under Your controllers** — Turn it on and choose **Reconnect**, even if the logo is flashing rapidly. Leave **Forget** alone. If a computer, phone or tablet is still using the controller, disconnect it there first.
- **Still connecting** — Hold **Pair** until the logo flashes rapidly. If it’s already flashing rapidly, skip that step. Press **OK** on the same row and choose **Pair again**. GFN can also offer this after a failed reconnect. **Back** dismisses the prompt.

Some [Xbox controllers remember one Bluetooth device at a time](https://news.xbox.com/en-us/2021/11/17/november-xbox-update/). Pairing with another device can replace the TV’s pairing, even if that device is off now. **Pair again** lets GFN replace this controller’s saved TV pairing if necessary. If the controller appears as a new device, choose it under **Nearby**. Verify that the Xbox light stays on and the D-pad moves the selection.

## Keep Developer Mode active

Open **Developer Mode** on the TV and check **Remain Session**. A full 1,000 hours is 41 days and 16 hours. The countdown runs from the last successful extension. Simply playing a game does not reset it.

| Method | When to use it |
| --- | --- |
| **Manual** | Press **Extend** in LG Developer Mode while online, before time runs out. A 30-day reminder gives a buffer for a 1,000-hour session. |
| **TV launch check** (experimental) | If you open GFN regularly, turn on **Settings → General → Renew on launch** in GFN. No computer needed. |
| **Weekly Mac backup** | Useful for long breaks. Check **Renew Developer Mode weekly from this Mac** after connecting, or choose **Enable weekly Mac renewal** on the Done screen after installation. |

**If time runs out**, LG no longer lets you extend that session. The next reboot disables Developer Mode and removes apps installed through it. Re-enable Developer Mode, restart the TV, enable Key Server, reconnect and reinstall. Set up renewal again. LG also lists ten TV reboots without network access as a reason Developer Mode turns off. [LG’s session rules](https://webostv.developer.lge.com/develop/getting-started/developer-mode-app)

### TV launch check

Enable **Settings → General → Renew on launch** on the TV. This setting starts off and applies to all GFN accounts on that TV. Turning it on triggers the first attempt. Each full launch tries again in the background. Resuming the app or starting a game within GFN skips this step.

Highlight **Renew on launch** to see **LG timer at last check**. The two values show what LG reported before and after the request in hours, minutes and seconds. They stay fixed until the next check. Open LG Developer Mode to check the time remaining now.

To repeat the test, wait a minute, press **Back** from the library, choose **Exit**, then reopen GFN from Home. Leave Mac renewal off and avoid pressing **Extend** while comparing readings.

| Status | Meaning |
| --- | --- |
| **On · renewed** | LG’s timer increased to within one minute of 1,000 hours. |
| **On · already near full** | Both readings were near 1,000 hours. No increase could be measured. |
| **On · check LG timer** | webOS hid the session. GFN asked [LG Developer Mode to extend](https://forum.webostv.developer.lge.com/t/whats-the-way-to-extend-dev-time-with-webos-cli/28033). Check **Remain Session** there and return with **Home**. Opening the screen alone does not confirm an extension. |
| **Failed** or **Unconfirmed** | Check the internet connection and LG’s timer. Use **Extend** manually if needed. |
| **Could not save setting** | Check TV storage. Use manual renewal until the setting saves. |

If the TV can read its LG session, GFN requests an extension silently every full start. Otherwise it can open LG Developer Mode at most once every seven days. A failed internet request does not switch apps. GFN saves the preference and the last visible fallback attempt locally. Silent readings stay in memory. The app sends its session token only to LG over HTTPS and keeps it out of saved settings and diagnostics.

### Weekly Mac backup

After installation, click **Enable weekly Mac renewal** on the Done screen. Pairing lasts ten minutes from connection. If it has expired, enable **Key Server** on the TV, reconnect, check **Renew Developer Mode weekly from this Mac**, leave old-app removal unchecked and click **Renew only**. This leaves the TV app in place.

The Mac asks LG for an extension when you enable renewal. After success, a background helper checks at login and daily at 12:15 local time. It requests another extension after seven days and retries on later checks if needed. One macOS user can manage one TV.

After setup, the TV and Mac do not need to be on at the same time. The installer can be closed. The helper exits after each check. Sign in to the Mac and keep it online regularly. Check the last successful renewal in the installer. If it falls behind, choose **Renew now** or use **Extend** on the TV before expiry. Turning off Mac renewal leaves the TV setting unchanged, and vice versa.

The helper contacts LG directly using the [webOS Dev Manager approach](https://github.com/webosbrew/dev-manager-desktop/blob/v1.99.22/src/app/info/renew-script/renew-script.sh.ts). LG can change the service. Before deleting the installer, choose **Turn off renewal** to remove the helper, schedule and renewal token.

## Pick a Home icon

The TV download uses **Ribbon**. In [GFN Installer](../README.md#1-choose-your-download) on Mac, choose **Ribbon** at the right of the row to match it, or pick any of the seven designs. The installer remembers your last successful choice and sends only that package to the TV.

| Eclipse | Green G | Sunset | Orbit | Folded G | Racing | **Ribbon** |
| --- | --- | --- | --- | --- | --- | --- |
| ![Eclipse](../tv/icons/eclipse/80.png) | ![Green G](../tv/icons/swirl/80.png) | ![Sunset](../tv/icons/sunset/80.png) | ![Orbit](../tv/icons/orbit/80.png) | ![Folded G](../tv/icons/fold/80.png) | ![Racing](../tv/icons/racing/80.png) | ![Ribbon](../tv/icons/ribbon/80.png) |

### Update or switch icons

Close any running game. In Dev Manager, [install the latest TV package](#install-with-webos-dev-manager) to use Ribbon. To keep a different design, reconnect with GFN Installer, choose the icon and select **Install and open**. Automatic player updates are disabled.

Version 1.4.12 updates versions 1.4.4 through 1.4.11 in place. The name on TV Home is **GFN**. The internal ID stays the same to preserve your existing installation.

The original **GFN webOS (dev)** app has its own ID and data. If detected, the installer offers to remove only `io.github.gfnwebos` version 0.2.0 after the TV accepts the new app’s launch request. Sign out of the old account first. Uninstalling an app can leave data outside its installation directory.

## What gets saved

- **TV address.** The Mac remembers the IP in preferences after you connect. Reading the address needs no Keychain access. If an older installer saved your TV and both fields are empty, choose **Use saved TV**.
- **Passphrase.** With **Save passphrase in Keychain** on, GFN Installer 1.4.9 and later request the saved TV pairing at launch. The installer checks that the saved code belongs to the displayed IP. Six dots next to **Edit** mean you can click **Connect**. If you cancel, choose **Unlock saved TV** to retry or type the TV code manually.
- **Keychain prompts.** Check that **GFN Installer** is asking for **GFN Installer — TV pairing** or the older **GFN C9 Installer — TV pairing**. Enter your login Keychain password only in the macOS dialog. **Allow** is temporary and macOS may ask twice for the same item. If you trust this build, choose [**Always Allow**](https://support.apple.com/guide/mac-help/kychn002/mac) on the first prompt to remember access. A [new build](build-tv.md#keychain-access-across-local-builds) may ask again.
- **Changing a code.** Click the eye to reveal it for 15 seconds or until you switch apps. Choose **Edit** to enter a different code. **Connect once** leaves the saved code unchanged. **Connect and save** updates it after a successful connection. Uncheck **Save passphrase in Keychain** to keep only the IP. **Forget TV** clears both. Neither action stops weekly renewal.
- **Renewal.** The helper stores a separate LG session token in the login Keychain. Its files are in `~/Library/Application Support/GFNWebOSCompanion/` and `~/Library/LaunchAgents/local.gfnweboscompanion.renewal.plist`.
- **Sign-in.** Verify the NVIDIA sign-in page on your phone. The TV stores game-service sign-in data. Sign out before giving the TV away. The installer removes temporary connection files after setup, on timeout or on exit.

Keep passphrases, session tokens, personal logs and sign-in codes private.
