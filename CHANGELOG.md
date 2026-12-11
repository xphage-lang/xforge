# Changelog

## v0.1.0 — 2026-12-10

The first release of xforge, the toolchain installer and
version manager for the
[XPhage](https://github.com/xphage-lang/XPhage) programming
language — the rustup-style layer beneath the compiler and
[XPM](https://github.com/xphage-lang/XPM). xforge is
**written in XPhage itself**; building it needs one
already-working ("seed") compiler, which its launcher finds
via `$XFORGE_XPHAGE`, `$XPHAGE_HOME`, or `PATH`.

### What it does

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

### Known limitations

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
