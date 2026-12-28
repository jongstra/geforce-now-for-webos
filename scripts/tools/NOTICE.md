# webOS CLI runtime

LG Electronics Inc. publishes [@webos-tools/cli 3.2.6](https://www.npmjs.com/package/@webos-tools/cli/v/3.2.6) under the [Apache License 2.0](LICENSE). The build uses a subset of the [upstream CLI](https://github.com/webos-tools/cli). The command implementations retain their upstream copyright and license headers.

## Changes in this distribution

The supplied `package.json` is a modified copy of LG’s manifest. It omits the postinstall hook and development dependencies. It updates the dependency ranges for body-parser, semver, tar and terser, and overrides the version of glob used by rimraf. The local `package-lock.json` pins the resulting dependency tree in place of LG’s shrinkwrap file. Installation skips package scripts and executable links.

The archive contains the CLI commands, libraries, configuration, help, schema and runtime dependencies needed for TV installation. It excludes the template projects, hosted-app packages, emulator key, SSH test fixtures and Windows helper. The installer uses a private temporary directory with an empty `.ssh` directory for the TV connection.

The archive includes LG’s original third-party notices in `LG-THIRD-PARTY-NOTICES.txt`. Consult `package-lock.json` for the versions in this build and each package’s files under `node_modules` for its license and attribution.
