# Installation and maintenance

[Start here](../README.md#install-and-play) · [Renewal](#keep-developer-mode-active) · [Icons](#pick-a-home-icon) · [Privacy](#what-gets-saved)

## Troubleshooting

- **Check the network.** Use the same trusted home network. Guest Wi-Fi can prevent devices from talking to each other. On the Mac, allow the installer under **System Settings → Privacy & Security → Local Network**.
- **Check the TV.** Open [Developer Mode](https://webostv.developer.lge.com/develop/getting-started/developer-mode-app). Leave **Dev Mode Status** on. Turn **Key Server** on for pairing. Enter the TV’s current IPv4 address and six-character passphrase exactly, including capital letters. A saved code can become outdated.
- **Connect again** if ten minutes have passed since you connected and you are still on the review screen. That timeout only closes the Mac connection. It does not expire the TV’s Developer Mode session.
- **If the app installs but closes immediately**, check [model exceptions](compatibility.md#check-these-exceptions-first). An installation can succeed even when the TV cannot open the decoder.

### Controller missing?

In **GFN C9 Test**, open **Controllers**. On a Bluetooth Xbox controller, hold the Pair button until the Xbox logo flashes quickly, then select the controller on screen. If it fails to reconnect after a full restart, try pairing it again here.

## Keep Developer Mode active

Open **Developer Mode** on the TV and check **Remain Session**. If it shows 1,000 hours, you have 41 days and 16 hours left. Simply opening or playing GFN C9 Test does not extend the session.

| Option | What to do |
| --- | --- |
| TV only | While the TV is online and time remains, press **Extend**. Confirm that the timer increased. For a 1,000-hour session, a reminder every 30 days leaves a buffer. |
| Automatic from a Mac | After **Connect**, select **Renew Developer Mode weekly from this Mac**. Choose **Install and open** for a new installation. For an existing installation, leave old-app removal unchecked and select **Renew only**. |

**If time runs out**, LG no longer lets you extend that session. At the next reboot the TV disables Developer Mode and uninstalls apps installed through it. Enable Developer Mode again, let the TV restart, turn on Key Server and reconnect with the installer. Reinstall GFN C9 Test and set up automatic renewal again if you use it.

LG also lists ten TV reboots without a network connection as a reason Developer Mode turns off. [LG’s session rules](https://webostv.developer.lge.com/develop/getting-started/developer-mode-app)

### How automatic renewal works

The Mac asks LG for an extension when you enable renewal. After success, a background helper checks at login and daily at 12:15 local time. It requests another extension after seven days and retries on later checks if needed. One macOS user can manage one TV.

The installer can be closed. Sign in to the Mac and keep it online regularly. Check the last successful renewal in the installer. If it falls behind, choose **Renew now** or use **Extend** on the TV before expiry. This build has no automatic renewal service on the TV.

The helper contacts LG directly using the [webOS Dev Manager approach](https://github.com/webosbrew/dev-manager-desktop/blob/v1.99.22/src/app/info/renew-script/renew-script.sh.ts). LG can change the service. Before deleting the installer, choose **Turn off renewal** to remove the helper, schedule and renewal token.

## Pick a Home icon

Choose one during installation. **Eclipse** is the default. All six use the same player and TV app ID (`local.gfn.c9test`). Only the selected package goes to the TV.

| | TV Home icon | Package for manual installation |
| --- | --- | --- |
| ![Eclipse](../tv/icons/eclipse/80.png) | **Eclipse (default)** | `build/local.gfn.c9test_1.4.6_arm.ipk` |
| ![Green G](../tv/icons/swirl/80.png) | Green G | `build/swirl/local.gfn.c9test_1.4.6_arm.ipk` |
| ![Sunset](../tv/icons/sunset/80.png) | Sunset | `build/sunset/local.gfn.c9test_1.4.6_arm.ipk` |
| ![Orbit](../tv/icons/orbit/80.png) | Orbit | `build/orbit/local.gfn.c9test_1.4.6_arm.ipk` |
| ![Folded G](../tv/icons/fold/80.png) | Folded G | `build/fold/local.gfn.c9test_1.4.6_arm.ipk` |
| ![Racing](../tv/icons/racing/80.png) | Racing | `build/racing/local.gfn.c9test_1.4.6_arm.ipk` |

### Update or switch icons

Close any running game. To change the icon, reconnect, choose a design and select **Install and open**. The Mac remembers the last successful selection. To update the player, [build the latest source](build-tv.md#build) and repeat the installation. Automatic player updates are disabled.

Package 1.4.6 can install over 1.4.4 or 1.4.5. The player still shows 1.4.4 because the package changed only the artwork and metadata. All six variants passed simulated installation tests and contain the same player executables as the C9 gameplay test.

The original **GFN webOS (dev)** app has its own ID and data. If detected, the installer offers to remove only `io.github.gfnwebos` version 0.2.0 after the TV accepts the new app’s launch request. Sign out of the old account first. Uninstalling an app can leave data outside its installation directory.

## What gets saved

- **Pairing.** With **Remember this TV in Keychain** enabled by default, the Mac saves one IP address and passphrase after a successful connection. Changing the IP clears the auto-filled passphrase. **Forget TV** clears the saved pair. Turning off the checkbox also prevents future saving. Neither stops renewal.
- **Renewal.** The helper stores a separate LG session token in the login Keychain. Its files are in `~/Library/Application Support/GFNWebOSCompanion/` and `~/Library/LaunchAgents/local.gfnweboscompanion.renewal.plist`.
- **Sign-in.** Verify the NVIDIA sign-in page on your phone. The TV stores game-service sign-in data. Sign out before giving the TV away. The installer cleans up temporary connection files on normal completion, timeout or exit.

Keep passphrases, session tokens, personal logs and sign-in codes private.
