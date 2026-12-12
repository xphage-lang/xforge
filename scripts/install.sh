#!/bin/sh
# ============================================================
# xforge installer — the unified installer (rustup model):
# downloads xforge, the XPhage compiler AND XPM.
#
#   curl -sSf https://raw.githubusercontent.com/xphage-lang/xforge/main/scripts/install.sh | sh
#   sh install.sh [VERSION]              # e.g. sh install.sh 0.1.0
#   sh install.sh --no-compiler          # tool only
#   sh install.sh --no-xpm               # skip the XPM component
#   sh install.sh --xpm-from-local xpm-0.1.0-...tar.gz
#   sh install.sh --compiler-version 0.1.0
#   sh install.sh --from-local xforge-0.1.0-x86_64-unknown-linux-gnu.tar.gz
#
# What it does:
#   1. detects OS/arch -> target triple
#      (Linux/macOS, x86_64/ARM64; Windows: install.ps1)
#   2. downloads xforge-<version>-<triple>.tar.gz + SHA256SUMS
#      from GitHub Releases (xphage-lang/xforge), verifies
#      SHA-256, installs the binary into
#      $XFORGE_HOME/bin (default ~/.xphage/bin, same dir as
#      the xphage shim, so one PATH entry covers both)
#   3. unless --no-compiler: installs the XPhage compiler
#      with its official installer (latest release, checksum
#      verified) if no default toolchain is present yet
#   4. unless --no-xpm: installs XPM (latest release archive,
#      SHA-256 verified) into the same bin dir; if no XPM
#      release exists yet it warns loudly and continues --
#      run `xforge component add xpm` once it is published
#   5. prints the PATH line to add.
# ============================================================
set -eu

REPO="xphage-lang/xforge"
BIN="xforge"
XFORGE_HOME="${XFORGE_HOME:-$HOME/.xphage}"
INSTALL_DIR="${INSTALL_DIR:-$XFORGE_HOME/bin}"
VERSION=""
FROM_LOCAL=""
WITH_COMPILER=1
COMPILER_VERSION=""
WITH_XPM=1
XPM_FROM_LOCAL=""
XPM_VERSION=""

while [ $# -gt 0 ]; do
    case "$1" in
        --from-local) [ $# -ge 2 ] || { echo "error: --from-local needs a file" >&2; exit 2; }
                      FROM_LOCAL=$2; shift 2 ;;
        --no-compiler) WITH_COMPILER=0; shift ;;
        --no-xpm) WITH_XPM=0; shift ;;
        --xpm-from-local) [ $# -ge 2 ] || { echo "error: --xpm-from-local needs a file" >&2; exit 2; }
                      XPM_FROM_LOCAL=$2; shift 2 ;;
        --xpm-version) [ $# -ge 2 ] || { echo "error: --xpm-version needs a version" >&2; exit 2; }
                      XPM_VERSION=${2#v}; shift 2 ;;
        --compiler-version) [ $# -ge 2 ] || { echo "error: --compiler-version needs a version" >&2; exit 2; }
                      COMPILER_VERSION=${2#v}; shift 2 ;;
        -h|--help) sed -n '2,27p' "$0"; exit 0 ;;
        -*) echo "error: unknown arg: $1" >&2; exit 2 ;;
        *) VERSION=$1; shift ;;
    esac
done
VERSION=${VERSION#v}

info() { printf 'info: %s\n' "$*"; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

detect_triple() {
    os=$(uname -s); arch=$(uname -m)
    if [ -n "${TERMUX_VERSION:-}" ] || [ "$(uname -o 2>/dev/null)" = "Android" ]; then
        die "Android/Termux: no prebuilt archive yet -- build from source (see the README); the compiler's Android support is CI-proven, release archives are not published for it yet"
    fi
    if [ "$os" = "Darwin" ] && { [ "$arch" = "x86_64" ] || [ "$arch" = "amd64" ]; }; then
        die "macOS x86_64 (Intel) is no longer supported: GitHub/Apple have retired the Intel Mac runners and the extra build cost is not sustainable for a solo project -- macOS arm64 (Apple Silicon) archives are published; Intel Macs can build from source"
    fi
    case "$arch" in
        x86_64|amd64) arch=x86_64 ;;
        arm64|aarch64) arch=aarch64 ;;
        *) die "unsupported architecture: $arch" ;;
    esac
    case "$os" in
        Linux)  echo "$arch-unknown-linux-gnu" ;;
        Darwin) echo "$arch-apple-darwin" ;;
        *) die "unsupported OS: $os (on Windows use scripts/install.ps1)" ;;
    esac
}

sha256_of() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print $1}'
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$1" | awk '{print $1}'
    else
        die "no sha256sum/shasum available to verify the download"
    fi
}

download() {
    if command -v curl >/dev/null 2>&1; then
        curl -sSfL "$1" -o "$2"
    elif command -v wget >/dev/null 2>&1; then
        wget -qO "$2" "$1"
    else
        die "need curl or wget to download"
    fi
}

verify_sums() {  # archive sumsfile
    expected=$(awk -v f="$(basename "$1")" '$2 == f || $2 == "*"f {print $1}' "$2")
    [ -n "$expected" ] || die "$(basename "$1") not listed in SHA256SUMS"
    actual=$(sha256_of "$1")
    [ "$actual" = "$expected" ] || die "SHA-256 mismatch for $(basename "$1")"
    info "checksum verified"
}

resolve_latest() {  # repo -> version
    command -v curl >/dev/null 2>&1 || die "need curl to resolve the latest release (or pass a version)"
    url=$(curl -sSI "https://github.com/$1/releases/latest" \
          | tr -d '\r' | awk 'tolower($1)=="location:"{print $2}')
    v=$(printf '%s' "$url" | sed -n 's|.*/tag/v\{0,1\}||p')
    [ -n "$v" ] || die "could not resolve latest release of $1 (none published yet?)"
    printf '%s' "$v"
}

TRIPLE=$(detect_triple)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/$BIN-install.XXXXXX")
trap 'rm -rf "$TMP"' EXIT INT TERM

if [ -n "$FROM_LOCAL" ]; then
    [ -f "$FROM_LOCAL" ] || die "no such file: $FROM_LOCAL"
    ARCHIVE="$TMP/$(basename "$FROM_LOCAL")"
    cp "$FROM_LOCAL" "$ARCHIVE"
    sums="$(dirname "$FROM_LOCAL")/SHA256SUMS"
    if [ -f "$sums" ]; then verify_sums "$ARCHIVE" "$sums";
    else info "no SHA256SUMS next to the archive; skipping verification (local file)"; fi
    if [ -z "$VERSION" ]; then
        VERSION=$(printf '%s' "$(basename "$FROM_LOCAL")" | sed -n "s/^$BIN-\([0-9][^-]*\)-.*/\1/p")
    fi
else
    [ -n "$VERSION" ] || { info "resolving latest release of $REPO"; VERSION=$(resolve_latest "$REPO"); }
    ASSET="$BIN-$VERSION-$TRIPLE.tar.gz"
    BASE="https://github.com/$REPO/releases/download/v$VERSION"
    info "downloading $ASSET"
    download "$BASE/$ASSET" "$TMP/$ASSET" \
        || die "download failed: $BASE/$ASSET (is v$VERSION released for $TRIPLE?)"
    download "$BASE/SHA256SUMS" "$TMP/SHA256SUMS" \
        || die "download failed: $BASE/SHA256SUMS"
    verify_sums "$TMP/$ASSET" "$TMP/SHA256SUMS"
    ARCHIVE="$TMP/$ASSET"
fi

[ -n "$VERSION" ] || die "could not determine version (pass it explicitly)"
info "installing $BIN $VERSION ($TRIPLE) into $INSTALL_DIR"
mkdir -p "$TMP/extract" "$INSTALL_DIR"
tar --no-same-owner -xzf "$ARCHIVE" -C "$TMP/extract"
FOUND=$(find "$TMP/extract" -maxdepth 2 -type f -name "$BIN" | head -1)
[ -n "$FOUND" ] || die "archive does not contain the $BIN binary"
cp "$FOUND" "$INSTALL_DIR/$BIN"
chmod +x "$INSTALL_DIR/$BIN"
info "$BIN $VERSION installed"

# ---- XPhage compiler (runtime dependency) ----
if [ "$WITH_COMPILER" = 1 ]; then
    if [ -z "$COMPILER_VERSION" ] && [ -f "$XFORGE_HOME/current" ] \
       && [ -x "$XFORGE_HOME/bin/xphage" ]; then
        info "XPhage compiler already installed (default: $(tr -d ' \t\r\n' < "$XFORGE_HOME/current"))"
    else
        info "installing the XPhage compiler (official installer)"
        download "https://raw.githubusercontent.com/xphage-lang/XPhage/main/scripts/install.sh" \
                 "$TMP/xphage-install.sh" \
            || die "could not download the XPhage installer"
        if [ -n "$COMPILER_VERSION" ]; then
            XFORGE_HOME="$XFORGE_HOME" sh "$TMP/xphage-install.sh" "$COMPILER_VERSION"
        else
            XFORGE_HOME="$XFORGE_HOME" sh "$TMP/xphage-install.sh"
        fi
    fi
fi


# ---- XPM component (package manager, rustup's cargo) ----
install_xpm() {
    if [ -n "$XPM_FROM_LOCAL" ]; then
        [ -f "$XPM_FROM_LOCAL" ] || die "no such file: $XPM_FROM_LOCAL"
        xarchive="$TMP/$(basename "$XPM_FROM_LOCAL")"
        cp "$XPM_FROM_LOCAL" "$xarchive"
        xsums="$(dirname "$XPM_FROM_LOCAL")/SHA256SUMS"
        if [ -f "$xsums" ]; then verify_sums "$xarchive" "$xsums";
        else info "no SHA256SUMS next to the XPM archive; skipping verification (local file)"; fi
        xversion=$(printf '%s' "$(basename "$XPM_FROM_LOCAL")" | sed -n "s/^xpm-\([0-9][^-]*\)-.*/\1/p")
        [ -n "$xversion" ] || xversion="local"
    else
        xversion="$XPM_VERSION"
        if [ -z "$xversion" ]; then
            info "resolving latest release of xphage-lang/XPM"
            xversion=$(resolve_latest "xphage-lang/XPM") || xversion=""
        fi
        if [ -z "$xversion" ]; then
            echo "warning: no XPM release is published yet; XPM was NOT installed" >&2
            echo "warning: once it is out, run: xforge component add xpm" >&2
            return 0
        fi
        xasset="xpm-$xversion-$TRIPLE.tar.gz"
        xbase="https://github.com/xphage-lang/XPM/releases/download/v$xversion"
        info "downloading $xasset"
        if ! download "$xbase/$xasset" "$TMP/$xasset"; then
            echo "warning: could not download $xasset; XPM was NOT installed" >&2
            echo "warning: retry later with: xforge component add xpm" >&2
            return 0
        fi
        download "$xbase/SHA256SUMS" "$TMP/xpm-SHA256SUMS" \
            || die "downloaded XPM but not its SHA256SUMS; refusing to install unverified"
        verify_sums "$TMP/$xasset" "$TMP/xpm-SHA256SUMS"
        xarchive="$TMP/$xasset"
    fi
    mkdir -p "$TMP/xpm-extract"
    tar --no-same-owner -xzf "$xarchive" -C "$TMP/xpm-extract"
    xfound=$(find "$TMP/xpm-extract" -maxdepth 2 -type f -name xpm | head -1)
    [ -n "$xfound" ] || die "XPM archive does not contain the xpm binary"
    cp "$xfound" "$INSTALL_DIR/xpm"
    chmod +x "$INSTALL_DIR/xpm"
    mkdir -p "$XFORGE_HOME/components"
    printf 'name = "xpm"\nversion = "%s"\n' "$xversion" > "$XFORGE_HOME/components/xpm.toml"
    info "xpm $xversion installed"
}
if [ "$WITH_XPM" = 1 ]; then
    if [ -z "$XPM_FROM_LOCAL" ] && [ -z "$XPM_VERSION" ] && [ -x "$INSTALL_DIR/xpm" ]; then
        info "XPM already installed (refresh with: xforge update)"
    else
        install_xpm
    fi
fi

# Verify the tool runs (compiler discovery via the shim dir).
if [ -f "$XFORGE_HOME/current" ]; then
    ver=$(tr -d ' \t\r\n' < "$XFORGE_HOME/current")
    XPHAGE_HOME="$XFORGE_HOME/toolchains/$ver/src" \
        "$INSTALL_DIR/$BIN" version >/dev/null 2>&1 \
        || die "installed $BIN does not run"
    info "$BIN verified"
fi

echo ""
echo "Add the install directory to your PATH:"
echo "  export PATH=\"$INSTALL_DIR:\$PATH\""
echo ""
echo "Then:  $BIN version   (xphage and xpm are in the same directory)"
