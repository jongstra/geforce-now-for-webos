# Installation and maintenance

[Start here](../README.md#install-and-play) · [Renewal](#keep-developer-mode-active) · [Icons](#pick-a-home-icon) · [Privacy](#what-gets-saved)

## Install from Windows

On Windows 10 or 11, [download the installer ZIP](https://github.com/jongstra/geforce-now-for-webos/releases/latest/download/GFN-Installer-macOS.zip) and select **Extract All**. Open the extracted folder `GFN Installer.app/Contents/Resources/`. Use the `.ipk` there for Eclipse or the one in a [design subfolder](#pick-a-home-icon) such as `ribbon/`. The installer and optional weekly backup run on macOS only.

1. Download [webOS Dev Manager for Windows](https://github.com/webosbrew/dev-manager-desktop#download). Use the x64 MSI on a typical Intel or AMD PC.
2. Connect the PC and TV to the same home network. Open LG’s **Developer Mode** app on the TV, sign in, enable **Dev Mode Status** and let the TV restart. Reopen Developer Mode and enable **Key Server**.
3. In Dev Manager add the TV in **Developer Mode** using its IP address and passphrase. Under **Apps**, click **Install** and select the IPK. Keep **Dev Mode Status** on and turn off **Key Server** after installation.
4. Open **GFN** on the TV, [pair a controller](../README.md#3-start-a-game) and [choose a renewal method](#keep-developer-mode-active). The PC can be off during play.

## Troubleshooting

- **Check the network.** Use the same trusted home network. Guest Wi-Fi can prevent devices from talking to each other. On the Mac, allow the installer under **System Settings → Privacy & Security → Local Network**.
- **Check the TV.** Open [Developer Mode](https://webostv.developer.lge.com/develop/getting-started/developer-mode-app). Leave **Dev Mode Status** on. Turn **Key Server** on for pairing. Enter the TV’s current IPv4 address and six-character passphrase exactly, including capital letters. A saved code can become outdated.
- **Connect again** if ten minutes have passed since you connected and you are still on the review screen. That timeout only closes the Mac connection. It does not expire the TV’s Developer Mode session.
- **If the app installs but closes immediately**, check [model exceptions](compatibility.md#check-these-exceptions-first). An installation can succeed even when the TV cannot open the decoder.

### Controller missing?

In **GFN**, open **Controllers**. On a Bluetooth Xbox controller, hold the Pair button until the Xbox logo flashes quickly, then select the controller on screen. If it fails to reconnect after a full restart, try pairing it again here.

## Keep Developer Mode active

Open **Developer Mode** on the TV and check **Remain Session**. A full 1,000 hours is 41 days and 16 hours. The countdown runs from the last successful extension. Simply playing a game does not reset it.

| Method | When to use it |
| --- | --- |
| **Manual** | Press **Extend** in LG Developer Mode while online, before time runs out. A 30-day reminder gives a buffer for a 1,000-hour session. |
| **TV launch check** (experimental) | If you open GFN regularly, turn on **Settings → General → Renew on launch** in GFN. No computer needed. |
| **Weekly Mac backup** | Useful for long breaks. After **Connect**, check **Renew Developer Mode weekly from this Mac**. After installation, choose **Enable weekly Mac renewal** on the Done screen. |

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

Choose one during installation. **Eclipse** is the default. The Mac installer remembers the last successful choice. All seven use the same player and TV app ID (`local.gfn.c9test`). Only the selected package goes to the TV.

| | TV Home icon | Package for manual installation |
| --- | --- | --- |
| ![Eclipse](../tv/icons/eclipse/80.png) | **Eclipse (default)** | `build/local.gfn.c9test_1.4.9_arm.ipk` |
| ![Green G](../tv/icons/swirl/80.png) | Green G | `build/swirl/local.gfn.c9test_1.4.9_arm.ipk` |
| ![Sunset](../tv/icons/sunset/80.png) | Sunset | `build/sunset/local.gfn.c9test_1.4.9_arm.ipk` |
| ![Orbit](../tv/icons/orbit/80.png) | Orbit | `build/orbit/local.gfn.c9test_1.4.9_arm.ipk` |
| ![Folded G](../tv/icons/fold/80.png) | Folded G | `build/fold/local.gfn.c9test_1.4.9_arm.ipk` |
| ![Racing](../tv/icons/racing/80.png) | Racing | `build/racing/local.gfn.c9test_1.4.9_arm.ipk` |
| ![Ribbon](../tv/icons/ribbon/80.png) | Ribbon | `build/ribbon/local.gfn.c9test_1.4.9_arm.ipk` |

### Update or switch icons

Close any running game. To change the icon, reconnect, choose a design and select **Install and open**. The Mac remembers the last successful selection. To update the player, [build the latest source](build-tv.md#build) and repeat the installation. Automatic player updates are disabled.

Version 1.4.9 updates versions 1.4.4 through 1.4.8 in place. The new name on TV Home is **GFN**. The internal ID stays the same to preserve your existing installation.

The original **GFN webOS (dev)** app has its own ID and data. If detected, the installer offers to remove only `io.github.gfnwebos` version 0.2.0 after the TV accepts the new app’s launch request. Sign out of the old account first. Uninstalling an app can leave data outside its installation directory.

## What gets saved

- **Pairing.** With **Remember this TV in Keychain** enabled by default, the Mac saves one IP address and passphrase after a successful connection. Changing the IP clears the auto-filled passphrase. **Forget TV** clears the saved pair. Turning off the checkbox also prevents future saving. Neither stops renewal.
- **Renewal.** The helper stores a separate LG session token in the login Keychain. Its files are in `~/Library/Application Support/GFNWebOSCompanion/` and `~/Library/LaunchAgents/local.gfnweboscompanion.renewal.plist`.
- **Sign-in.** Verify the NVIDIA sign-in page on your phone. The TV stores game-service sign-in data. Sign out before giving the TV away. The installer removes temporary connection files after setup, on timeout or on exit.

Keep passphrases, session tokens, personal logs and sign-in codes private.
