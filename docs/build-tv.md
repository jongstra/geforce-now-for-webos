# Build GFN

[Quick start](../README.md#install-and-play) · [Test the build](#test-the-build) · [Licenses](#credits-and-licensing)

## Set up the Mac

Use an Apple silicon Mac running macOS 15 or later. Open Terminal and run `uname -m`. It should say `arm64`. If it says `x86_64` on an Apple silicon Mac, reopen Terminal without Rosetta.

1. Install Apple’s Command Line Tools with `xcode-select --install` if needed. Let the installation finish.
2. Install [Node.js](https://nodejs.org/) 22 or later with npm, [CMake](https://cmake.org/download/) and [Python](https://www.python.org/downloads/macos/) 3.9 or later. If you already use Homebrew, `brew install node cmake python` provides all three.
3. Install [rustup](https://rustup.rs/) and reopen Terminal. The build uses a specific Rust compiler with its library sources.

Check that `node -v`, `npm -v`, `cmake --version`, `python3 --version` and `rustup --version` all print versions. If Terminal cannot find CMake, enable its command-line tools from the CMake app.

**First time here?** [Return to step 1](../README.md#1-choose-your-download) and paste the command block. That block downloads the repository and does the build below for you. LG’s CLI and TV SDK are downloaded automatically.

## Build

If you already have the source, open Terminal in its top-level folder. To update an unmodified Git checkout, run `git pull --ff-only` first. Then run these commands in order.

```sh
rustup toolchain install nightly-2026-10-08 --profile minimal --component rust-src
./scripts/build-tv.sh
./scripts/build-mac.sh
open "build/GFN Installer.app"
```

Keep Node.js installed for future TV connections. The Mac app is signed locally. [Continue with the TV](../README.md#2-connect-and-install-with-gfn-installer).

### Mac unlock across local builds

[Mac unlock](setup.md#use-one-mac-unlock) keeps the encrypted TV pairing on the same Mac across builds. The installer checks for the file at startup. Only **Unlock with Mac** requests authentication. For upgrades, preserve the `TVPairing.v1` format, the `macUnlockTVAddress` preference and the hardware protection settings.

The default signature is local to this build. If you have a Mac code signing identity, you can [reuse it across builds](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements).

```sh
GFN_SIGNING_IDENTITY="Your code signing identity" ./scripts/build-mac.sh
```

Weekly renewal uses a separate helper and LG session token in the login Keychain.

## Packages

The public TV download comes from `build/ribbon/local.gfn.c9test_1.4.12_arm.ipk`.
The Eclipse package sits directly in `build/`. Each [other icon](setup.md#pick-a-home-icon)
has its own subdirectory. Keep all seven in place to build the Mac installer.
New builds select Ribbon on first use and honor a previously saved choice.
The packaging step adds the artwork and updates the metadata around the same
1.4.12 player. All seven packages share the C9 app ID, so the upstream client can
stay installed alongside it. You can build without a TV or account credentials.

The TV build also writes `build/GFNwebOS-1.4.12-source.tar.gz` with the patched player source. Keep it with the installer for the same release.

## Test the build

Run `python3 Tests/check-icons.py` to verify the launcher images, metadata,
file permissions, license files and matching executables across all seven packages.
If you have the original 1.4.12 IPK before the icon step from the same build, you can pass its path as
an argument to compare the player binaries against it.

Run `./Tests/test.sh` after building the installer. The tests use loopback ports 9991 and 9922 and simulate the TV, credentials, authentication and launch services. They also check file permissions and link handling with temporary data. They do not measure gaming performance.

On a Mac with a Secure Enclave, `GFN_TEST_SECURE_ENCLAVE=1 ./Tests/test.sh` also verifies that a temporary encrypted pairing requires authentication. Keep the screen unlocked during the test so macOS can create the temporary key. The check disables prompts and uses dummy data.

To check the real prompt count, [set up Mac unlock](setup.md#use-one-mac-unlock). Click **Back** if you are at the icon screen. **Lock** should clear the filled code. Cancel **Unlock with Mac** and verify that the code stays locked. Try again and check for six dots after one successful authentication. Quit and reopen the installer to check that launch is quiet. No TV installation is needed.

The TV build runs the package comparison automatically. To run the Rust tests, apply `tv/c9.patch` to a separate checkout of the pinned upstream revision and run `cargo +nightly-2026-10-08 test --package=gfn-app --features sim` there. The simulator needs the [upstream desktop dependencies](https://github.com/Maurxp/GFNwebOS/blob/v1.4.3/docs/BUILDING.md). Use `renewal::tests` after the command to run only the offline renewal tests.

## Package the Mac installer

After building and testing, run `./scripts/package-mac.sh`. It checks the signature, creates `build/GFN-Installer-macOS.zip`, extracts it to verify the app and writes a SHA-256 checksum. The script runs locally. Leave the app, packages and ZIP in the ignored `build/` folder.

For a public release, tag the exact source commit used to build the app. Run `./scripts/package-release.sh` to stage the verified Mac ZIP, the bundled Ribbon package as `GFN-webOS.ipk`, matching TV source and `SHA256SUMS.txt` in a new directory under `build/`. Attach those four files to that tag’s [GitHub Release](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository). Include the Mac requirements and local signing status in the release notes. Keep the filenames for the ZIP, IPK and checksums unchanged so download links follow the latest release.

Check the download and checksum before retiring the previous installer asset where permitted. Keep the source tags intact. This updates the download without rewriting Git history.

## What the scripts do

The Mac script bundles LG’s CLI and all seven packages into the installer. You do not need a global CLI installation.

On first use the TV script downloads the [webOS native toolchain for Darwin arm64](https://github.com/webosbrew/native-toolchain/releases/tag/webos-d7ed7ee.6)
with GCC 12.2.0. It checks the archive's SHA-256 before unpacking it and relocates
the SDK into `build/tv/webos-d7ed7ee.6/`. Cargo also needs network access to fill
its dependency cache. A full cross-compile can take several minutes.

The script checks [GFNwebOS v1.4.3](https://github.com/Maurxp/GFNwebOS/tree/4d1bc2f1867cb258a0b4cb475185c95cb945ecf9)
against commit `4d1bc2f1867cb258a0b4cb475185c95cb945ecf9` before checkout.
It applies [the C9 changes](../tv/c9.patch) in a temporary directory under
`build/tv/` and uses the upstream locked dependencies and ARM compiler flags.
It remaps local source paths, runs the upstream packaging check for incompatible
ARM instructions, and prints all seven package checksums. Only the SDK is cached
under `build/tv/`. The checkout and intermediate binaries are temporary.

The source revision, Rust toolchain, SDK archive and dependency lockfiles are
pinned. Different host tools can still produce different package checksums.
The package includes the upstream licenses and notices. If you redistribute an
IPK, make its corresponding source and build instructions available too.

## Reuse a local toolchain or build the TV packages offline

For an existing, relocated copy of the same SDK, set `WEBOS_SDK` to the absolute
path of the directory containing `bin/arm-webos-linux-gnueabi-gcc`. If you move
the repository after an automatic SDK download, remove the generated
`build/tv/webos-d7ed7ee.6/` directory and rerun the script to relocate a fresh copy.

With the SDK, compiler and Cargo dependency cache already available, point
`GFN_UPSTREAM` at a local Git checkout containing the `v1.4.3` tag. The script
uses the tagged commit, ignoring edits in that checkout.

```sh
GFN_UPSTREAM=/path/to/GFNwebOS CARGO_NET_OFFLINE=true ./scripts/build-tv.sh
```

## Player changes

This project applies [a source patch](../tv/c9.patch) to [Maurxp/GFNwebOS v1.4.3](https://github.com/Maurxp/GFNwebOS/tree/v1.4.3), the native LG TV client. The original C9 changes were made on December 28–29, 2026.

- [duffpl/gfn-webos](https://github.com/duffpl/gfn-webos) provides the underlying TV interface, input handling and hardware playback.
- [OpenNOW](https://github.com/OpenCloudGaming/OpenNOW), via [the webOS port](https://github.com/duffpl/OpenNOW), handles sign-in, library, queue, sessions and streaming.
- The Mac installer uses [LG’s webOS CLI](../scripts/tools/NOTICE.md). Its optional backup follows [webOS Dev Manager’s renewal approach](https://github.com/webosbrew/dev-manager-desktop/blob/v1.99.22/src/app/info/renew-script/renew-script.sh.ts).

The versions 1.4.4 through 1.4.12 identify this project’s builds. Version 1.4.7 added opt-in TV renewal. Version 1.4.8 added silent renewal on every full start and a weekly limit on opening Developer Mode. Version 1.4.9 updated the app names. Version 1.4.10 added Ultra+ and a single pass over H.264 and HEVC frames. Version 1.4.11 adjusts presentation timestamps when the source slows down in 120 fps mode. It also reduces per-packet work and separates the three video frame counters.

Version 1.4.12 adds [Xbox reconnection from the saved controller](setup.md#controller-missing). GFN waits up to three seconds for an incoming Xbox connection before making one outgoing request. The [webOS Bluetooth service](https://www.webosose.org/docs/reference/ls2-api/com-webos-service-bluetooth2/#api-error-codes-reference) can report that a connection is in progress or already open. GFN waits for the TV to report the HID profile, with a 30-second limit. It stops polling when the connection settles or a game starts.

After **Pair again** is confirmed, GFN checks the device and tries the saved address first. Only an explicit “already paired” refusal followed by a fresh check that the controller is still disconnected allows it to replace that pairing. The automatic search matches only the same Bluetooth address. No adapter reset or experimental HCI commands are used.

- The upstream player already uses hardware decoding, even video timestamps, prompt controller input, and attempts to pause Wi-Fi Direct discovery and switch to Game mode. It tries to restore those settings on normal exit. Firmware support varies. If interrupted, check the TV's picture mode and Screen Share settings.
- This build reports discovery status, receive gaps, queue delays and audio underruns. It measures Starfish presentation at callback time, so callback processing delays no longer inflate that estimate.
- It reuses packet buffers, removes a full-frame diagnostic scan, throttles a progress check and avoids a redundant controller wakeup. During decoder stalls it requests a fresh keyframe and skips stale frames once it has a safe restart point.
- The 48 kHz stereo audio path keeps a rolling tail. A late burst can resume with less added silence. If queued audio exceeds 80 ms, the player retains the newest 40 ms to catch up. No small buffer can recreate sound that never arrived.
- The C9 presets avoid AV1. Automatic upstream updates, sandbox repair and an experimental Bluetooth recovery path are disabled. Rebuild to update.

## Credits and licensing

Copyright © 2026 Thomas Jongstra for the original project contributions. Upstream code and assets retain their respective notices.

NVIDIA and GeForce NOW are trademarks of NVIDIA Corporation. This independent project is not sponsored, endorsed or supported by NVIDIA or LG. The seven launcher illustrations were generated for this community project and are included under the [MIT license](../LICENSE). They are independent artwork. See [NVIDIA’s brand guidelines](https://www.nvidia.com/en-us/about-nvidia/legal-info/logo-brand-usage/).

The original Mac helper, scripts, tests and documentation are [MIT licensed](../LICENSE), except for the [LG CLI material](../scripts/tools/NOTICE.md). The TV patch and resulting client follow the upstream [GPL-3.0-or-later license](../tv/COPYING). Modified files under the vendored OpenNOW directory also retain [OpenNOW's MIT notice](../tv/OpenNOW-LICENSE). Upstream third-party licenses are bundled in the TV package.
