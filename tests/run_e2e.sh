#!/bin/sh
# xforge end-to-end tests.
#
# Fully offline: toolchains are installed from a local compiler
# tree, a local git fixture, and a .zip fixture. XFORGE_HOME is
# pointed at a temp dir throughout -- the real ~/.xphage is
# never touched.
#
# Fixtures:
#   * "0.1.0-dev"     -- the REAL compiler tree ($XPHAGE_HOME),
#                        built for real (--backend=std, for speed;
#                        the LLVM path is exercised by install's
#                        auto-detection elsewhere).
#   * "0.0.9-fixture" -- a doctored minimal "compiler tree": its
#                        Makefile produces a shell-script binary
#                        with a distinct --version marker. It is
#                        NOT a real compiler; it exists so that
#                        list/use/shim switching is observable
#                        without a second full compiler build.
#   * "0.0.8-zip"     -- the same fixture, installed from a .zip.
#
# Prints PASS/FAIL per step; exits non-zero if any step fails.
# The scratch directory is kept (and printed) on failure.

set -u
REPO=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
XFORGE="$REPO/xforge"
if [ -z "${XPHAGE_HOME:-}" ]; then
    XPHAGE_HOME="$HOME/workspace/xphage_analysis/X-Phage"
fi
export XPHAGE_HOME
if [ ! -x "$XPHAGE_HOME/bin/xphage" ] && [ ! -x "$XPHAGE_HOME/build/llvm/xphage" ] && [ ! -x "$XPHAGE_HOME/build/std/xphage" ]; then
    echo "FAIL: no seed xphage compiler under $XPHAGE_HOME (set XPHAGE_HOME)"
    exit 1
fi
# Source tree installed as the real toolchain: in CI the seed is
# the latest release archive (no Makefile), so the tree is a
# separate checkout passed via XFORGE_E2E_TREE.
E2E_TREE="${XFORGE_E2E_TREE:-$XPHAGE_HOME}"
if [ ! -f "$E2E_TREE/Makefile" ]; then
    echo "FAIL: no compiler source tree at $E2E_TREE (set XFORGE_E2E_TREE)"
    exit 1
fi

TMP=$(mktemp -d /tmp/xforge-e2e.XXXXXX)
export XFORGE_HOME="$TMP/xforge-home"
echo "xforge e2e scratch: $TMP"
FAILN=0
PASSN=0

say_pass() { PASSN=$((PASSN + 1)); echo "PASS: $1"; }
say_fail() { FAILN=$((FAILN + 1)); echo "FAIL: $1"; }

expect_out() {
    desc=$1; want=$2; shift 2
    out=$("$@" 2>&1) && rc=0 || rc=$?
    if [ $rc -eq 0 ] && printf '%s' "$out" | grep -qF "$want"; then
        say_pass "$desc"
    else
        say_fail "$desc (rc=$rc; wanted '$want'; got: $(printf '%s' "$out" | tail -3))"
    fi
}

expect_fail() {
    desc=$1; shift
    if "$@" >/dev/null 2>&1; then
        say_fail "$desc (command succeeded unexpectedly)"
    else
        say_pass "$desc"
    fi
}

expect_fail_out() {
    desc=$1; want=$2; shift 2
    out=$("$@" 2>&1) && rc=0 || rc=$?
    if [ $rc -ne 0 ] && printf '%s' "$out" | grep -qF "$want"; then
        say_pass "$desc"
    else
        say_fail "$desc (rc=$rc; wanted failure containing '$want'; got: $(printf '%s' "$out" | tail -3))"
    fi
}

check_file() {
    if [ -f "$2" ]; then say_pass "$1"; else say_fail "$1 (missing file $2)"; fi
}

gitc() { git -c user.email=e2e@xforge.test -c user.name="xforge e2e" "$@"; }

SHIM="$XFORGE_HOME/bin/xphage"
TC="$XFORGE_HOME/toolchains"

# ---------- 1. version ----------
expect_out "xforge version" "xforge 0.1.0" "$XFORGE" version

# ---------- 2. install the real compiler tree ----------
expect_out "install real tree as 0.1.0-dev" "installed 0.1.0-dev (build: std" \
    "$XFORGE" install 0.1.0-dev --from "$E2E_TREE" --backend std
check_file "toolchain metadata written" "$TC/0.1.0-dev/toolchain.toml"
check_file "toolchain binary installed" "$TC/0.1.0-dev/bin/xphage"
check_file "shim generated" "$SHIM"
if grep -qF 'build = "std"' "$TC/0.1.0-dev/toolchain.toml"; then
    say_pass "metadata records build=std honestly"
else
    say_fail "metadata records build=std honestly"
fi
expect_out "first install becomes current" "0.1.0-dev" "$XFORGE" current
expect_out "list marks the current toolchain" "* 0.1.0-dev" "$XFORGE" list

# ---------- 3. the shim delegates to the real compiler ----------
out=$("$SHIM" --version 2>&1) && rc=0 || rc=$?
if [ $rc -eq 0 ] && printf '%s' "$out" | grep -qF "X-Phage Language" \
    && ! printf '%s' "$out" | grep -qF "fixture"; then
    say_pass "shim delegates to the real toolchain"
else
    say_fail "shim delegates to the real toolchain (rc=$rc; got: $out)"
fi
mkdir -p "$TMP/hello"
cd "$TMP/hello"
ln -s "$TC/0.1.0-dev/src/xprt" xprt
printf 'pulse main() {\n    beam "hello via shim"\n}\n' > hello.xp
expect_out "shim compiles and runs a program" "hello via shim" "$SHIM" hello.xp

# ---------- 4. doctored fixture toolchain (git) ----------
FIX="$TMP/fixture-b"
mkdir -p "$FIX/library" "$FIX/xprt"
cat > "$FIX/fake-xphage.sh" <<'EOF'
#!/bin/sh
# Doctored fixture compiler for the xforge e2e suite: NOT a
# real compiler. --version prints a distinct marker; compiling
# a program "runs" it by printing the smoke marker.
for a in "$@"; do
    if [ "$a" = "--version" ]; then
        echo "X-Phage Language v0.0.9-fixture"
        echo "  LLVM: disabled (build with -DENABLE_LLVM=ON)"
        exit 0
    fi
done
echo "fixture-compiled-and-ran: xforge-smoke-ok"
exit 0
EOF
cat > "$FIX/Makefile" <<'EOF'
all: build/std/xphage

xprt:
	@mkdir -p xprt

build/std/xphage: fake-xphage.sh
	mkdir -p build/std
	cp fake-xphage.sh build/std/xphage
	chmod +x build/std/xphage
EOF
echo "# fixture" > "$FIX/library/README.md"
cd "$FIX"
gitc init -q
gitc add -A
gitc commit -qm "fixture toolchain 0.0.9"
FIX_HEAD=$(git rev-parse HEAD)
cd "$TMP"
expect_out "install fixture from a local git tree" "installed 0.0.9-fixture (build: std" \
    "$XFORGE" install 0.0.9-fixture --from "$FIX" --backend std
if grep -qF "commit = \"$FIX_HEAD\"" "$TC/0.0.9-fixture/toolchain.toml"; then
    say_pass "metadata records the source git commit"
else
    say_fail "metadata records the source git commit (meta: $(cat "$TC/0.0.9-fixture/toolchain.toml"))"
fi

# ---------- 5. the same fixture from a .zip ----------
(cd "$FIX" && zip -qr "$TMP/fixture-b.zip" . -x './.git/*' './build/*')
expect_out "install fixture from a .zip" "installed 0.0.8-zip (build: std" \
    "$XFORGE" install 0.0.8-zip --from "$TMP/fixture-b.zip" --backend std
expect_out "list shows all three toolchains" "0.0.8-zip" "$XFORGE" list

# ---------- 6. switching ----------
expect_out "use switches the default" "current toolchain: 0.0.9-fixture" "$XFORGE" use 0.0.9-fixture
expect_out "current follows the switch" "0.0.9-fixture" "$XFORGE" current
out=$("$SHIM" --version 2>&1) && rc=0 || rc=$?
if [ $rc -eq 0 ] && printf '%s' "$out" | grep -qF "v0.0.9-fixture"; then
    say_pass "shim resolves to the switched toolchain"
else
    say_fail "shim resolves to the switched toolchain (rc=$rc; got: $out)"
fi
expect_out "which reports the active toolchain" "version: 0.0.9-fixture (global default)" "$XFORGE" which

# ---------- 7. per-project pinning ----------
mkdir -p "$TMP/proj"
cd "$TMP/proj"
expect_out "local pins the project" "pinned this project to 0.1.0-dev" "$XFORGE" local 0.1.0-dev
check_file "pin file written" "$TMP/proj/.xphage-version"
out=$("$SHIM" --version 2>&1) && rc=0 || rc=$?
if [ $rc -eq 0 ] && printf '%s' "$out" | grep -qF "X-Phage Language" \
    && ! printf '%s' "$out" | grep -qF "fixture"; then
    say_pass "shim honours the project pin over the global default"
else
    say_fail "shim honours the project pin over the global default (rc=$rc; got: $out)"
fi
expect_out "which is pin-aware" "pinned by .xphage-version" "$XFORGE" which
cd "$TMP"

# ---------- 8. env / doctor ----------
expect_out "env points XPHAGE_HOME at the current tree" \
    "export XPHAGE_HOME='$TC/0.0.9-fixture/src'" "$XFORGE" env
out=$(PATH="$XFORGE_HOME/bin:$PATH" "$XFORGE" doctor 2>&1) && rc=0 || rc=$?
if [ $rc -eq 0 ] && printf '%s' "$out" | grep -qF "doctor: all checks passed"; then
    say_pass "doctor passes on a healthy setup"
else
    say_fail "doctor passes on a healthy setup (rc=$rc; got: $(printf '%s' "$out" | tail -4))"
fi

# ---------- 9. removal rules ----------
expect_fail_out "removing the current toolchain is refused" \
    "is the current toolchain" "$XFORGE" remove 0.0.9-fixture
expect_out "removing a non-current toolchain" "removed 0.0.8-zip" "$XFORGE" remove 0.0.8-zip
expect_out "use the real toolchain again" "current toolchain: 0.1.0-dev" "$XFORGE" use 0.1.0-dev
expect_out "now the fixture can be removed" "removed 0.0.9-fixture" "$XFORGE" remove 0.0.9-fixture
out=$("$XFORGE" list 2>&1)
if printf '%s' "$out" | grep -qF "0.0.9-fixture"; then
    say_fail "list no longer shows removed toolchains"
else
    say_pass "list no longer shows removed toolchains"
fi

# ---------- 10. failure cases ----------
expect_fail_out "install from a nonexistent path fails cleanly" \
    "is not a directory" "$XFORGE" install 9.9.9 --from /nonexistent/compiler-tree --backend std
expect_fail_out "reinstalling without --force is refused" \
    "already installed" "$XFORGE" install 0.1.0-dev --from "$E2E_TREE" --backend std
expect_fail_out "using a missing toolchain fails" \
    "is not installed" "$XFORGE" use 9.9.9
expect_out "remove the last toolchain with --force" "removed 0.1.0-dev" "$XFORGE" remove 0.1.0-dev --force
expect_fail "current fails once the default is gone" "$XFORGE" current
expect_out "list is empty at the end" "no toolchains installed" "$XFORGE" list


# ---------- 11. unified installer: components + default install ----------
# Simulated XPM release archive (XPM itself is not released yet
# when this suite was written): a shell-script xpm with a
# version marker, packaged exactly like a release archive,
# with a real SHA256SUMS next to it.
XPMFIX="$TMP/xpm-fixture/xpm-0.1.0-x86_64-unknown-linux-gnu"
mkdir -p "$XPMFIX"
cat > "$XPMFIX/xpm" <<'EOF'
#!/bin/sh
echo "xpm 0.1.0"
EOF
chmod +x "$XPMFIX/xpm"
(cd "$TMP/xpm-fixture" && tar -czf xpm-0.1.0-x86_64-unknown-linux-gnu.tar.gz \
    xpm-0.1.0-x86_64-unknown-linux-gnu \
    && sha256sum xpm-0.1.0-x86_64-unknown-linux-gnu.tar.gz > SHA256SUMS)
XPM_ARCHIVE="$TMP/xpm-fixture/xpm-0.1.0-x86_64-unknown-linux-gnu.tar.gz"

expect_out "component list shows xpm missing" "xpm     not installed" \
    "$XFORGE" component list
expect_out "component add xpm from a local archive (checksum verified)" \
    "installed component xpm 0.1.0" \
    "$XFORGE" component add xpm --from "$XPM_ARCHIVE"
check_file "xpm lands in the shim bin dir" "$XFORGE_HOME/bin/xpm"
expect_out "installed xpm runs" "xpm 0.1.0" "$XFORGE_HOME/bin/xpm" version
expect_out "component list shows xpm 0.1.0" "xpm     0.1.0" \
    "$XFORGE" component list
expect_fail_out "unknown component is refused" "unknown component" \
    "$XFORGE" component add nope

# Fake official compiler installer: mimics the real one's
# layout contract (toolchains/<v>/bin/xphage + current pointer)
# without any network. xforge must run it via
# $XFORGE_COMPILER_INSTALLER instead of duplicating downloads.
cat > "$TMP/fake-xphage-install.sh" <<'EOF'
#!/bin/sh
set -eu
mkdir -p "$XFORGE_HOME/toolchains/0.1.0/bin" "$XFORGE_HOME/toolchains/0.1.0/src" "$XFORGE_HOME/bin"
printf '#!/bin/sh\necho "X-Phage Language v0.1.0"\n' > "$XFORGE_HOME/toolchains/0.1.0/bin/xphage"
chmod +x "$XFORGE_HOME/toolchains/0.1.0/bin/xphage"
printf '0.1.0\n' > "$XFORGE_HOME/current"
echo "fake official installer: done"
EOF
expect_out "xforge install (no version) = compiler + XPM unified" \
    "done -- xphage and xpm" \
    env XFORGE_COMPILER_INSTALLER="$TMP/fake-xphage-install.sh" \
    "$XFORGE" install --xpm-from "$XPM_ARCHIVE"
expect_out "unified install set the current toolchain" "0.1.0" "$XFORGE" current
expect_out "update refreshes compiler + XPM" "update complete" \
    env XFORGE_COMPILER_INSTALLER="$TMP/fake-xphage-install.sh" \
    "$XFORGE" update --xpm-from "$XPM_ARCHIVE"
expect_out "component remove xpm" "removed component xpm" \
    "$XFORGE" component remove xpm
expect_fail_out "removing xpm twice fails cleanly" "is not installed" \
    "$XFORGE" component remove xpm
expect_out "install --no-xpm skips the component" "skipping XPM" \
    env XFORGE_COMPILER_INSTALLER="$TMP/fake-xphage-install.sh" \
    "$XFORGE" install --no-xpm

# ---------- summary ----------
echo "----------------------------------------"
echo "xforge e2e: $PASSN passed, $FAILN failed"
if [ $FAILN -eq 0 ]; then
    rm -rf "$TMP"
    exit 0
fi
echo "scratch kept for debugging: $TMP"
exit 1
