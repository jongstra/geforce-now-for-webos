# Build GFN C9 Test on an Apple silicon Mac

The default package is `build/local.gfn.c9test_1.4.6_arm.ipk` (Eclipse).
The [other five icons](../README.md#pick-a-home-icon) have separate packages in
subdirectories of `build/`. Keep all six in place to build the Mac installer.
The packaging step adds the artwork and updates the metadata around the same
1.4.4 player. All six packages share the C9 app ID, so the upstream client can
stay installed alongside it. You can build without a TV or account credentials.

## Set up the Mac

Use a native arm64 shell. Install Apple's Command Line Tools with
`xcode-select --install` if needed. Install [rustup](https://rustup.rs/),
CMake and Python 3.9 or later. If you already use Homebrew, `brew install cmake python`
provides the last two. Then install the pinned Rust compiler and library sources.

```sh
rustup toolchain install nightly-2026-10-08 --profile minimal --component rust-src
```

## Build

Run the following command at the root of this repository.

```sh
./scripts/build-tv.sh
```

On first use the script downloads the [webOS native toolchain for Darwin arm64](https://github.com/webosbrew/native-toolchain/releases/tag/webos-d7ed7ee.6)
with GCC 12.2.0. It checks the archive's SHA-256 before unpacking it and relocates
the SDK into `build/tv/webos-d7ed7ee.6/`. Cargo also needs network access to fill
its dependency cache. A full cross-compile can take several minutes.

The script checks [GFNwebOS v1.4.3](https://github.com/Maurxp/GFNwebOS/tree/4d1bc2f1867cb258a0b4cb475185c95cb945ecf9)
against commit `4d1bc2f1867cb258a0b4cb475185c95cb945ecf9` before checkout.
It applies [the C9 changes](../tv/c9.patch) in a temporary directory under
`build/tv/` and uses the upstream locked dependencies and ARM compiler flags.
It remaps local source paths, runs the upstream packaging check for incompatible
ARM instructions, and prints all six package checksums. Only the SDK is cached
under `build/tv/`. The checkout and intermediate binaries are temporary.

Run `python3 Tests/check-icons.py` to verify the launcher images, metadata,
file permissions, license files and matching executables across all six packages.
If you have the original 1.4.4 IPK from the same build, you can pass its path as
an argument to compare the player binaries against it.

The source revision, Rust toolchain, SDK archive and dependency lockfiles are
pinned. Different host tools can still produce different package checksums.
The package includes the upstream licenses and notices. If you redistribute an
IPK, make its corresponding source and build instructions available too.

## Reuse a local toolchain or build offline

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
