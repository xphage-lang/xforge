# Changelog

All notable changes to xforge are documented here.

Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/);
versioning follows [Semantic Versioning](https://semver.org/) — see
[RELEASING.md](RELEASING.md) for how a release is cut.

**How this file is used:** entries go under `[Unreleased]` *as the work
happens* — in the same commit or PR as the change, not reconstructed
afterward from memory or commit messages. When `scripts/cut-release.sh`
runs at release time, it moves `[Unreleased]`'s content under the new
version heading automatically and generates the GitHub release body
from it — see [RELEASING.md](RELEASING.md). An empty `[Unreleased]`
at release time means nothing gets published, so keep it current.

Group entries under `Added`, `Changed`, `Fixed`, `Removed`, or
`Security` (omit sections that don't apply). Write each entry as one
clear sentence describing the user- or contributor-facing effect.
A `Known gaps` section may follow the groups when a release ships
with limitations worth stating plainly — honesty about gaps is part
of the release notes, not an afterthought.

## [Unreleased]

## [0.1.1] - 2026-12-12

### Added

- `xforge doctor` is backend- and platform-aware: it reports
  the host platform, probes the XIL native backend
  (`--backend=xil-native`, Linux x86_64) on the current
  toolchain as information (older toolchains simply lack
  it), and warns plainly on Android/Termux (no prebuilt
  archives yet -- source builds; compiler Android support
  is CI-proven) and on Intel Macs. Toolchain metadata
  records `xil-native` among the backends on Linux x86_64.

### Removed

- macOS x86_64 (Intel) release archives and component
  downloads: the Intel Mac runners are retired and the
  extra build time/compute is not sustainable; macOS arm64
  (Apple Silicon) continues. The installer and
  `xforge component` now explain this instead of 404ing.

## [0.1.0] - 2026-12-11

The first release of xforge, the toolchain installer and
version manager for the
[XPhage](https://github.com/xphage-lang/XPhage) programming
language — the rustup-style layer beneath the compiler and
[XPM](https://github.com/xphage-lang/XPM). xforge is
**written in XPhage itself**; building it needs one
already-working ("seed") compiler, which its launcher finds
via `$XFORGE_XPHAGE`, `$XPHAGE_HOME`, or `PATH`.

### Added

- **Unified installer (the rustup model).** `xforge install`
  with no version installs the latest XPhage compiler (through
  its official install script — never a duplicated download
  path) **and** XPM, the package manager (latest release
  archive, SHA-256 verified), into `~/.xphage/bin` alongside
  xforge itself, so one PATH entry covers all three — like
  rustup installs rustc + cargo. `xforge update` refreshes
  compiler + XPM, and `xforge component list|add|remove xpm`
  manages the XPM component individually (`--from <archive>`
  for a local archive). The one-command `install.sh` /
  `install.ps1` do the same triple install (`--no-xpm` /
  `-NoXpm` to skip). If no XPM release exists yet, installers
  warn loudly and continue with compiler + xforge instead of
  failing silently. `xforge install <version> --from ...`
  keeps its original meaning (build a labelled toolchain from
  source).

- **Windows and Linux ARM64 support.** Release archives now
  cover the same six platforms as the XPhage compiler: Linux
  x86_64 + ARM64, macOS arm64 + x86_64, and Windows x86_64 +
  ARM64 (`.zip` with `xforge.exe` plus its bundled MinGW
  runtime DLLs). The shell layer is cmd.exe-aware (quoting,
  `rmdir`/`mklink /J` junction staging, `.exe` handling,
  drive-letter paths, `xphage.bat` shim, cmd-style `env`
  output, PowerShell `Expand-Archive` for zip sources), and
  tree copying is pure XPhage instead of `cp`/`tar`. On
  Windows, installing toolchains from source needs `git` and
  MSYS2 `make`/`g++` on `PATH`.
- CI and the release workflow build xforge with the **latest
  official XPhage release** for each platform
  (checksum-verified against its `SHA256SUMS`, fail-loud)
  instead of a from-source seed compiler; the launcher also
  accepts the release-archive layout
  (`$XPHAGE_HOME/bin/xphage`).

- `xforge install <version> [--from <source>]` — install a
  toolchain from a local path, `file://` archive, zip, or git
  source; builds are staged and verified before being moved
  into place, and metadata records what was actually built
  (including whether the LLVM backend is present — an LLVM
  failure falls back to transpiler-only with a loud warning,
  never silently).
- `list`, `use`/`default`, `current`, `remove`/`uninstall`,
  `which`, `doctor`, `env` — the full rustup-style surface for
  managing installed toolchains under `$XFORGE_HOME`
  (default `~/.xphage`).
- Per-project pinning via `.xphage-version`, honoured by a
  generated PATH shim; `eval "$(xforge env)"` wires up
  `XFORGE_HOME`, `PATH`, and `XPHAGE_HOME`.

### Fixed

- CI/release compiler fetch no longer depends on the `gh`
  CLI being on `PATH` (the MSYS2 shell on Windows runners
  starts with a minimal `PATH` without GitHub CLI, which
  failed every Windows job instantly): `fetch-xphage.sh`
  tries `gh`, then falls back loudly to `curl` + the public
  GitHub API, with the same mandatory `SHA256SUMS`
  verification either way. Windows DLL bundling now also
  covers `/usr/bin` DLLs and fails in the build step, with
  `ldd` output, if anything is unresolved.

### Known gaps

- **Source builds only for toolchains.** `xforge install`
  still builds the compiler from source; prebuilt
  release-archive downloads (with the specification's
  SHA-256 + Ed25519 verification) are not implemented yet,
  and v0.1.0 performs no checksum or signature verification
  of installed toolchains.
- `install latest` / `install nightly`, `list --available`,
  and `update` are not implemented — they need a releases
  feed.
- The current-toolchain marker is a pointer file, not a
  symlink.
- Developed and tested on Linux (x86_64 + ARM64 e2e in CI);
  macOS arm64 and Windows (x86_64 + ARM64) are smoke-tested
  in CI (build, version/help, use/current/which/local/shim/
  remove on Windows), not yet by the full e2e suite. A full
  source install on Windows additionally needs MSYS2
  `make`/`g++` and is not yet CI-proven end to end.
