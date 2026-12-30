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
| **Weekly Mac backup** | Useful for long breaks. Enable weekly renewal when you connect or on the Done screen after installation. |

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

**Already on?** Just click **Install and open**. Updates keep your schedule. Starting with GFN Installer 1.4.10, the review screen shows the status and last successful renewal. In earlier versions, leave **Refresh weekly renewal from this Mac** unchecked to keep your current setup.

GFN Installer 1.4.16 and later can share one weekly backup with other compatible installers on your Mac. It renews Developer Mode for every sideloaded app on the selected TV. Changing the saved pairing leaves the backup on its original TV. Switching windows refreshes the status.

New setups use **webOS Renewal**. If your Mac already runs **GFNRefresh**, the installer keeps that helper and its schedule. Only one helper is needed. Use GFN Installer 1.4.17 or later to manage **webOS Renewal**.

**First time or inactive?** Select **Enable weekly Mac renewal** or **Restore weekly Mac renewal**. You can also do this on the Done screen for ten minutes after connecting. To set it up without reinstalling, connect with **Key Server** on, select weekly renewal, leave old-app removal unchecked and click **Renew only**.

The Mac asks LG for an extension when you enable renewal. After success, a background helper checks at login and daily at 12:15 local time. It requests another extension after seven days and retries on later checks if needed. One macOS user can manage one TV.

After setup, the TV and Mac do not need to be on at the same time. Close the installer and keep your Mac signed in and online regularly. The helper exits after each check. If renewal falls behind, you can still press **Extend** on the TV before expiry.

In GFN Installer 1.4.10 or later, choose **Manage** next to the weekly status.

- **Renew now** requests an extension using the Mac’s saved LG session.
- **Use this TV…** appears after connecting. Confirm to switch the shared backup to this TV or replace its LG session after signing in again. Older versions call this **Use connected TV…**.
- **Turn off…** asks before removing the shared Mac schedule, helper and renewal token for all installers. The saved TV pairing and **Renew on launch** setting stay unchanged.

The helper contacts LG directly using the [webOS Dev Manager approach](https://github.com/webosbrew/dev-manager-desktop/blob/v1.99.22/src/app/info/renew-script/renew-script.sh.ts). LG can change the service.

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

GFN Installer remembers the TV address in Mac preferences. **Remember passphrase with Mac unlock** is checked by default on supported Macs. If you turn it off, it stays off until you turn it back on. Enter your Mac password only in a macOS dialog.

### Use one Mac unlock

1. **First connection** — Enter the TV address and the six characters shown in Developer Mode. Leave **Remember passphrase with Mac unlock** checked and click **Connect and save**. The installer saves only a verified code. You can stop at the icon screen.
2. **Next time** — Click **Unlock with Mac** and use Touch ID or your Mac password. Six dots mean the code is ready. Click **Connect**. Cancelling leaves it locked.
3. **To lock again** — Click **Lock** or close the window. To try it from the icon screen, click **Back** first. No TV update is needed.

Mac unlock keeps an encrypted file at `~/Library/Application Support/GFN Installer/TVPairing.v1` using this Mac’s [Secure Enclave](https://developer.apple.com/documentation/security/protecting-keys-with-the-secure-enclave). On a different Mac, set it up again. When Mac unlock is unavailable you can still connect manually.

**Upgrading from Keychain** — If you only used Keychain, enter the TV code once to set up Mac unlock. The installer leaves the old **GFN Installer — TV pairing** and **GFN C9 Installer — TV pairing** entries untouched.

### Changing or removing a saved code

Compatible installers on this Mac can use one saved TV. In GFN Installer 1.4.15 and later you have three choices.

- Use **Enter code** or **Edit** and choose **Connect once** to keep the shared pairing. To change it for all compatible installers, choose **Replace and connect…** and confirm. The TV must accept the new code first.
- Uncheck **Remember passphrase with Mac unlock** to stop using the pairing in GFN. The shared code stays saved.
- Choose **Forget TV…** and confirm to remove the shared code and GFN’s address. Weekly renewal stays unchanged.

In Installer 1.4.14, **Connect and save** can replace an existing pairing and turning off **Remember** asks to remove the saved code for everyone using it.

### Other data

- **Renewal.** The helper stores a separate LG session token in the login Keychain. Its files are in `~/Library/Application Support/GFNWebOSCompanion/` and `~/Library/LaunchAgents/local.gfnweboscompanion.renewal.plist`.
- **Sign-in.** Verify the NVIDIA sign-in page on your phone. The TV stores game-service sign-in data. Sign out before giving the TV away. The installer removes temporary connection files after setup, on timeout or on exit.

Keep passphrases, session tokens, personal logs and sign-in codes private.
