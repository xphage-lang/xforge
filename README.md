![xforge — the XPhage Toolchain Manager](assets/xforge-banner-readme.png)

# xforge — the XPhage Toolchain Manager

[![CI](https://github.com/xphage-lang/xforge/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/xphage-lang/xforge/actions/workflows/ci.yml)
[![Latest Release](https://img.shields.io/github/v/release/xphage-lang/xforge?style=flat&label=release&color=6C63FF)](https://github.com/xphage-lang/xforge/releases/latest)
[![License](https://img.shields.io/badge/license-AGPL--3.0-00B8D4?style=flat)](LICENSE)
[![Written in XPhage](https://img.shields.io/badge/written%20in-XPhage-E040FB?style=flat)](https://github.com/xphage-lang/XPhage)

xforge is the toolchain installer and version manager for the
[XPhage](https://github.com/xphage-lang/XPhage) programming language:
it installs, switches between, and removes versions of the XPhage
**compiler itself** — the layer beneath both the compiler and
[XPM](https://github.com/xphage-lang/XPM), the package manager. It
is the third of the three ecosystem tools (XPM → Spore → xforge)
and is **written in XPhage itself**.

> Status: **v0.1.0** — minimum viable, matching the first stable
> compiler release. See *Limitations* for what is deliberately
> not here yet.

Design follows the XPhage ecosystem specification, **section 19**
(xforge — Toolchain Installer and Version Manager): the rustup-style
command surface (`install`, `default`, `list`, `uninstall`,
`local`, `which`, `doctor`), per-project pinning via
`.xphage-version` (spec 19.4), and a strict separation of concerns —
xforge manages compilers, XPM manages packages, neither does the
other's job (spec 19.2).

## Hosting plan

All XPhage ecosystem repositories live under the GitHub organisation
**`xphage-lang`**:

| Repo | Contents |
|---|---|
| `xphage-lang/XPhage` | the compiler and standard library |
| `xphage-lang/XPM` | the package manager |
| `xphage-lang/Spore` | the registry index (one TOML file per package) |
| `xphage-lang/xforge` | this tool |

Web content is hosted with **GitHub Pages** under the project's custom
domain: `https://xphage.eu.cc/<repo>`. (The specification was
written against `xphage.dev` URLs; that domain does not exist, and the
URLs above are the honest current equivalent. Nothing in xforge depends
on any website.)

## Bootstrap note (a documented substitution)

Specification 19.5 prescribes implementing xforge in Go, because a
toolchain manager written in the language it installs has a
chicken-and-egg problem: building it requires the very compiler it
exists to install. That reasoning is sound — and it is addressed
here the same way XPM and Spore address it: xforge is written in
XPhage, and its launcher builds it with a **seed compiler** (any
already-working `xphage`: a hand-built tree, or later an
xforge-installed toolchain). The seed requirement is real and is
not hidden: on a machine with no XPhage compiler at all, xforge
cannot bootstrap itself, and the first compiler must still be
built by hand from the XPhage tree (`make`, ~1 minute). A future
standalone seed binary (the spec's Go rationale) remains the right
long-term answer for first-ever installation on a bare machine;
v0.1.0 targets developers who already build the compiler from
source, which is currently the only way to obtain it at all.

## Install / build

One command is the **unified installer** (the rustup model):
xforge, the XPhage compiler **and** XPM, the package manager
(latest official releases, SHA-256 verified):

```sh
curl -sSf https://raw.githubusercontent.com/xphage-lang/xforge/main/scripts/install.sh | sh
```

Windows (PowerShell):

```powershell
irm https://raw.githubusercontent.com/xphage-lang/xforge/main/scripts/install.ps1 | iex
```

All three install into `~/.xphage/bin` (one PATH entry covers
`xphage`, `xpm` and `xforge`); pass `--no-compiler` /
`-NoCompiler` for the tool only, or `--no-xpm` / `-NoXpm` to
skip the package manager. The compiler is installed through its
official installer — xforge never duplicates that download
logic. If no XPM release exists yet, the installer warns loudly
and continues with compiler + xforge; run
`xforge component add xpm` once it is published.


Release archives cover Linux x86_64 + ARM64, macOS arm64
(Apple Silicon only -- Intel Macs are no longer supported,
as the Intel runners are retired), and Windows x86_64 +
ARM64. Android/Termux has no prebuilt archive yet; build
from source there (`.zip` with `xforge.exe`
plus its bundled MinGW runtime DLLs — keep them together).
From source, xforge ships as XPhage source plus a launcher;
you need a seed `xphage` compiler: the latest official
XPhage release archive works (`XPHAGE_HOME` at the extracted
archive), as does a hand-built tree.

```sh
git clone https://github.com/xphage-lang/xforge
cd xforge
export XPHAGE_HOME=/path/to/XPhage     # the seed compiler tree
./xforge version                       # builds bin/xforge on first run
```

The launcher (`./xforge`) compiles `src/` into `bin/xforge` on
first use (and whenever the sources change), then execs it.
Seed compiler discovery, first match wins:

1. `$XFORGE_XPHAGE`
2. `$XPHAGE_HOME/bin/xphage` (release archive), then
   `$XPHAGE_HOME/build/llvm/xphage`, then `$XPHAGE_HOME/build/std/xphage`
3. `xphage` on `$PATH` (with `$XPHAGE_HOME` set, for `library/`)

## Usage

```sh
xforge install                   # unified default: compiler + XPM (rustup model)
xforge update                    # update compiler + XPM to latest releases
xforge component list|add|remove xpm   # manage components
xforge install <version> [--from <source>] [--backend=auto|llvm|std] [--force]
xforge list                       # installed toolchains (* = current)
xforge use <version>              # set the global default (alias: default)
xforge current                    # print the global default version
xforge which                      # active version (pin-aware) + its paths
xforge local <version>            # pin this project (.xphage-version)
xforge remove <version> [--force] # uninstall (alias: uninstall)
xforge env                        # print export lines for your shell
xforge doctor                     # toolchain health checks
xforge version | help
```

Then put the shim directory on your PATH once:

```sh
eval "$(xforge env)"    # XFORGE_HOME, PATH (shim dir), XPHAGE_HOME
```

### Installing a toolchain

`xforge install <version>` fetches the compiler source, builds it
in place, verifies the result, and records metadata. The version
is a **label you choose** (see *Version source* below). Sources,
in priority order:

| `--from` value | Behaviour |
|---|---|
| *(omitted)* | Clone the default remote `https://github.com/xphage-lang/XPhage` and check out `<version>` as a tag/branch when it resolves there (otherwise its default HEAD, with a warning, installed under your label) |
| a local directory (or `file://` path) | Copy the tree (source snapshot: no `build/`, no `.git`, no stray `a.out*` artifacts) |
| a `.zip` file | Unzip it; the tree may be at the zip root or in a single top-level directory (the layout of the project's checkpoint zips) |
| a git URL (`https://…`, `git@…`) | Clone it, check out `<version>` as above |

A source must look like an XPhage compiler tree (`Makefile` and
`library/` at its root) or the install aborts. Installs are
staged and only moved into place after the build **and**
verification succeed, so a failed install never leaves a
half-installed toolchain behind.

**Building.** If an LLVM 18 dev tree is found (`$XFORGE_LLVM_ROOT`,
then `$LLVM_ROOT`, then `~/llvm18/usr`, then `/usr` — the root is
the directory containing `include/llvm-18`, as the compiler
Makefile expects), xforge builds the LLVM compiler
(`make LLVM=1 LLVM_ROOT=…`, all three backends: transpiler, LLVM,
XIL). Otherwise it builds the transpiler-only compiler
(`make`, backends: transpiler, XIL). `--backend=llvm|std` forces
a preference; `--backend=auto` (the default) prefers LLVM. If an
LLVM build *fails*, xforge falls back to the transpiler-only
build **with a loud warning** — it never claims an LLVM toolchain
it did not build, and the metadata records what was actually
produced.

**Verification.** Before an install is accepted, the built binary
must run (`--version`) and must compile *and run* a hello-world
program (for LLVM builds, also with `--backend=llvm`). Build
output is shown verbatim, not captured away.

### Layout

Everything lives under one root: `$XFORGE_HOME`, default
`~/.xphage`.

```
~/.xphage/
├── toolchains/
│   └── <version>/
│       ├── src/             the compiler source tree (snapshot)
│       ├── bin/xphage       the built compiler binary
│       └── toolchain.toml   install metadata (see below)
├── current                  pointer FILE: the default version's name
└── bin/
    └── xphage               generated shim (see below)
```

The default is a plain pointer **file**, not a symlink: portable,
inspectable with `cat`, and trivially read by the shim and by
other tools.

Metadata (`toolchain.toml`, flat `key = "value"` lines):

```toml
version   = "0.1.0-dev"          # the install-time label
source    = "/path/to/X-Phage"   # where it was installed from
commit    = "f1098f…"            # source git HEAD, "" when none
build     = "llvm"               # or "std" -- what was ACTUALLY built
backends  = "transpiler,llvm,xil"
llvm_root = "/home/you/llvm18/usr"
binary    = "bin/xphage"
tree      = "src"
installed = "2026-12-10 09:24:04"
```

### Version source (an honest pre-v0.1.0 note)

The compiler tree today has **no `VERSION` file**, is **not
itself a git checkout**, and its `--version` banner still prints
a stale pre-release string (a known compiler-tree issue, being
fixed in that repo separately). So xforge cannot ask the compiler
what version it is — and does not try: it never parses the banner.
The **install-time label is the version**, and when the source is
a git checkout its exact HEAD commit is recorded alongside it, so
any installed toolchain is traceable to precise source. Once the
compiler gains a `VERSION` file / correct banner, xforge can
start cross-checking labels against it; `xforge doctor` already
cross-checks the recorded `build` kind against the binary's
banner.

### The shim and discovery (how everything finds the compiler)

`$XFORGE_HOME/bin/xphage` is a tiny **generated shell script**
(xforge itself is XPhage; generating a shell shim is the rustup
pattern — a stable entry point that delegates). On each call it
resolves the toolchain to run:

1. A `.xphage-version` pin file, walking up from the caller's
   directory (written by `xforge local <version>`, spec 19.4) —
   per-project pinning with no manual switching;
2. else the global default in `$XFORGE_HOME/current`.

It then exports `XPHAGE_HOME=<toolchain>/src` (so the compiler
resolves its `library/` and `xprt/` from the right tree) and
execs that toolchain's `bin/xphage` with all arguments. Put the
one shim directory on PATH and `xphage` is always the active
toolchain.

**Working with XPM — no XPM changes needed.** XPM discovers its
compiler via `$XPM_XPHAGE`, `$XPHAGE_HOME`, or `xphage` on PATH.
The supported convention with xforge is:

```sh
eval "$(xforge env)"
```

which exports `XPHAGE_HOME=$XFORGE_HOME/toolchains/<current>/src`
— a full compiler tree (xforge builds in place, so the binary is
at `build/llvm/xphage` or `build/std/xphage` under it, and the
stdlib `.xh` files XPM reads are in its `library/`), exactly the
layout XPM's discovery expects — and puts the shim directory on
PATH. One caveat:
`XPHAGE_HOME` is a snapshot of the *current* toolchain — after
`xforge use <other>`, re-run `eval "$(xforge env)"` (or start a
new shell) so XPM follows the switch. `xforge doctor` warns when
`XPHAGE_HOME` no longer matches the current toolchain. A cleaner
long-term fix inside XPM (teaching its launcher to consult
`$XFORGE_HOME/current` directly) is recorded as a follow-up in
the xforge v0.1.0 report; it is deliberately not done from here,
since the repos are independent.

Note the compiler's own link step looks for `xprt/` relative to
the *working directory* when compiling a program (a pre-existing
compiler behaviour): compiling by hand in a fresh directory needs
an `xprt/` symlink there, which is why verification and the tests
stage one. XPM stages it automatically inside each project's
`target/`, so XPM-driven projects are unaffected.

### doctor

`xforge doctor` (spec 19.3) checks: `git`/`make`/a C++ compiler
on PATH; LLVM 18 dev-tree availability (info); the current
toolchain is installed, executable, runs, agrees with its
metadata about its build kind, and compiles+runs a hello-world
program; the shim exists and is executable; the shim directory
is on PATH; and `XPHAGE_HOME` matches the current toolchain.
It exits non-zero if any hard check fails.

## Implementation notes

- **Language: XPhage.** `src/main.xp` (model, commands),
  `src/util.xh` (shell/git/file helpers), `xforge` (launcher),
  `tests/run_e2e.sh` (offline end-to-end suite). Process
  execution is the stdlib `os_exec`; output the user should
  watch (builds) is inherited verbatim, queries are captured
  via the temp-file idiom, exactly as in XPM.
- xforge drives `git` and `make` as external tools (plus
  `unzip` on POSIX / PowerShell `Expand-Archive` on Windows
  for zip sources); tree copying and removal are its own.

## Limitations (v0.1.0, honestly)

- **Toolchain installs are source builds only.** The spec's
  distribution mechanism (19.9) is prebuilt archives from
  GitHub Releases, with mandatory SHA-256 + Ed25519
  verification (19.8). Compiler releases exist now, but
  `xforge install` does not download them yet: v0.1.0 builds
  from source and performs **no** checksum or signature
  verification of installed toolchains. (CI/release builds of
  xforge itself do use the latest official compiler release,
  checksum-verified.)
- **`install latest` / `install nightly`, `list --available`,
  and `update` are not implemented** (spec 19.3): they need a
  releases feed that does not exist. `install <version>` with a
  git source is the working path.
- **Windows/macOS are smoke-tested, not e2e-proven**: Linux
  (x86_64 + ARM64) runs the full e2e suite in CI; macOS arm64
  and Windows (x86_64 + ARM64) are CI smoke tests. On Windows
  the shim is `bin/xphage.bat`, `xforge env` prints cmd-style
  `set` lines, and installing a toolchain from source needs
  `git` plus MSYS2 `make`/`g++` on PATH.
- The install-time version label is trusted (see *Version
  source*): xforge records the source commit when it can, but
  it cannot yet prove a tree *is* the version its label claims.
- Removing a toolchain that a project pins (`.xphage-version`)
  is not detected — the pin will simply fail to resolve in the
  shim, with a clear error, until the toolchain is reinstalled
  or the pin updated.
- The seed-compiler bootstrap constraint described above.

## Tests

```sh
XPHAGE_HOME=/path/to/XPhage tests/run_e2e.sh
```

Fully offline (local tree, local git fixture, local zip;
`XFORGE_HOME` pointed at a temp dir — the real `~/.xphage` is
never touched): a real install of the current compiler tree,
metadata honesty, first-install-becomes-current, shim delegation
to the real compiler (including compiling and running a program
through it), a doctored fixture toolchain with a distinct
`--version` marker, zip installs, `use` switching proven through
the shim, per-project pinning proven through the shim, `env`,
`doctor`, removal rules (current refused, `--force`), and clean
failures (nonexistent source, duplicate install, missing
toolchain). Prints PASS/FAIL per step and exits non-zero on
failure.

## License

xforge is an official project of AeonCoreX and part of the XPhage
ecosystem. It is free software, licensed under the GNU Affero General
Public License v3.0 (AGPL-3.0). See [LICENSE](LICENSE) for the full
text.
