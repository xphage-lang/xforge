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

The first release of xforge, the toolchain installer and
version manager for the
[XPhage](https://github.com/xphage-lang/XPhage) programming
language — the rustup-style layer beneath the compiler and
[XPM](https://github.com/xphage-lang/XPM). xforge is
**written in XPhage itself**; building it needs one
already-working ("seed") compiler, which its launcher finds
via `$XFORGE_XPHAGE`, `$XPHAGE_HOME`, or `PATH`.

### Added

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

### Known gaps

- **Source builds only.** Prebuilt release-archive downloads
  (with the specification's SHA-256 + Ed25519 verification)
  arrive once compiler releases exist to download; v0.1.0
  performs no checksum or signature verification of
  toolchains.
- `install latest` / `install nightly`, `list --available`,
  and `update` are not implemented — they need a releases
  feed.
- The current-toolchain marker is a pointer file, not a
  symlink.
- Developed and tested on Linux only; Windows/macOS are not
  yet verified.
