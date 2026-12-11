#!/bin/sh
# fetch-xphage.sh -- download the LATEST official XPhage
# release archive for a target triple, verify it against the
# release's SHA256SUMS, and extract it.
#
#   sh scripts/fetch-xphage.sh <triple> <dest-dir>
#
# CI and the release workflow build xforge with the compiler
# users actually have -- the latest published XPhage release
# from xphage-lang/XPhage -- never a from-source seed build.
# Any failure (no latest release, missing asset, checksum
# mismatch, bad archive layout) exits non-zero with the reason
# on stderr; there is deliberately NO fallback to building the
# compiler from source, which would silently test/ship against
# a different compiler than the one users run.
#
# Download route, in order (each step logged, never silent):
#   1. gh CLI, if present and working ($GH_TOKEN in CI).
#   2. curl + the public GitHub API, if gh is missing or
#      fails. This matters on Windows: the MSYS2 shell that
#      setup-msys2 provides starts with a minimal PATH that
#      does not include "C:\Program Files\GitHub CLI", so a
#      gh-only script dies instantly there even though gh is
#      installed on the runner. The release is public, so the
#      API route needs no credentials; $GH_TOKEN is sent when
#      set, purely to stay clear of unauthenticated rate
#      limits. Either route ends at the same SHA256SUMS
#      verification -- the fallback changes the transport,
#      never the trust check.
#
# Also requires: tar or unzip (python3 zipfile/tarfile as a
# last resort), and sha256sum or shasum or python3 or openssl
# for the checksum. No Rust/rustup/cargo is needed anywhere:
# xforge is XPhage, built by the downloaded xphage binary.
# The extracted tree is the release layout:
#   <dest>/bin/xphage(.exe)  <dest>/library/  <dest>/xprt/
# i.e. <dest> is a ready-made XPHAGE_HOME.
set -eu

TRIPLE=${1:?usage: fetch-xphage.sh <triple> <dest-dir>}
DEST=${2:?usage: fetch-xphage.sh <triple> <dest-dir>}
REPO=xphage-lang/XPhage

log() { echo "fetch-xphage: $*"; }
die() { echo "fetch-xphage: ERROR: $*" >&2; exit 1; }

# Append (never prepend, so MSYS2/POSIX tools keep winning)
# the standard locations of the Windows gh.exe/curl.exe and
# the usual POSIX tool dirs. On Linux/macOS these either do
# not exist or are already on PATH, so this is a no-op there.
for d in "/c/Program Files/GitHub CLI" \
         "/c/Program Files (x86)/GitHub CLI" \
         "/c/Windows/System32" \
         /usr/bin /usr/local/bin /opt/homebrew/bin; do
    case ":$PATH:" in
        *":$d:"*) ;;
        *) [ -d "$d" ] && PATH="$PATH:$d" ;;
    esac
done
export PATH

# A Windows-spelling dest (C:\... or C:/...) becomes unix
# spelling for the shell's own commands.
case "$DEST" in
    [A-Za-z]:\\*|[A-Za-z]:/*)
        if command -v cygpath >/dev/null 2>&1; then
            DEST=$(cygpath -u "$DEST")
        fi
        ;;
esac

case "$TRIPLE" in
    *windows*) EXT=zip ;;
    *)         EXT=tar.gz ;;
esac

log "triple=$TRIPLE dest=$DEST archive=xphage-*-$TRIPLE.$EXT"
log "tools: gh=$(command -v gh 2>/dev/null || echo MISSING) curl=$(command -v curl 2>/dev/null || echo MISSING) unzip=$(command -v unzip 2>/dev/null || echo MISSING) tar=$(command -v tar 2>/dev/null || echo MISSING) sha256sum=$(command -v sha256sum 2>/dev/null || echo MISSING)"
if [ -n "${GH_TOKEN:-}" ]; then
    log "GH_TOKEN is set"
else
    log "GH_TOKEN not set (public release; unauthenticated API rate limits apply)"
fi

TMP=$(mktemp -d "${TMPDIR:-/tmp}/fetch-xphage.XXXXXX")
trap 'rm -rf "$TMP"' EXIT INT TERM
TAG=""

fetch_via_gh() {
    command -v gh >/dev/null 2>&1 || return 1
    log "trying gh ($(command -v gh))"
    TAG=$(gh release view --repo "$REPO" --json tagName --jq .tagName) || return 1
    [ -n "$TAG" ] || return 1
    log "latest $REPO release is $TAG; downloading via gh"
    gh release download "$TAG" --repo "$REPO" \
        --pattern "xphage-*-$TRIPLE.$EXT" \
        --pattern "SHA256SUMS" \
        --dir "$TMP" || return 1
}

fetch_via_curl() {
    command -v curl >/dev/null 2>&1 || return 1
    log "trying curl ($(command -v curl)) + GitHub API"
    # Clear any partial gh download so the archive count
    # check below sees only this route's files.
    rm -f "$TMP"/xphage-* "$TMP/SHA256SUMS"
    api="https://api.github.com/repos/$REPO/releases/latest"
    if [ -n "${GH_TOKEN:-}" ]; then
        curl -fsSL --retry 3 \
            -H "Accept: application/vnd.github+json" \
            -H "Authorization: Bearer $GH_TOKEN" \
            -o "$TMP/release.json" "$api" || return 1
    else
        curl -fsSL --retry 3 \
            -H "Accept: application/vnd.github+json" \
            -o "$TMP/release.json" "$api" || return 1
    fi
    TAG=$(sed -n 's/.*"tag_name":[[:space:]]*"\([^"]*\)".*/\1/p' \
        "$TMP/release.json" | head -n 1)
    [ -n "$TAG" ] || return 1
    log "latest $REPO release is $TAG; downloading via curl"
    urls=$(grep -o '"browser_download_url":[[:space:]]*"[^"]*"' \
        "$TMP/release.json" | sed 's/.*:[[:space:]]*"//; s/"$//')
    archive_url=""
    sums_url=""
    for u in $urls; do
        case "$u" in
            */xphage-*-"$TRIPLE"."$EXT") archive_url=$u ;;
            */SHA256SUMS)                sums_url=$u ;;
        esac
    done
    if [ -z "$archive_url" ] || [ -z "$sums_url" ]; then
        echo "fetch-xphage: $TAG has no xphage-*-$TRIPLE.$EXT and/or SHA256SUMS asset; assets were:" >&2
        echo "$urls" >&2
        return 1
    fi
    log "archive URL: $archive_url"
    curl -fsSL --retry 3 -o "$TMP/$(basename "$archive_url")" \
        "$archive_url" || return 1
    curl -fsSL --retry 3 -o "$TMP/SHA256SUMS" "$sums_url" || return 1
}

if fetch_via_gh; then
    log "download route: gh"
elif fetch_via_curl; then
    log "download route: curl + GitHub API (gh missing or failed above)"
else
    die "could not download the latest $REPO release for $TRIPLE via gh or curl (see errors above)"
fi
ls -la "$TMP"

# Exactly one archive must have matched.
ARCHIVE=""
COUNT=0
for f in "$TMP"/xphage-*-"$TRIPLE"."$EXT"; do
    [ -e "$f" ] || continue
    ARCHIVE=$f
    COUNT=$((COUNT + 1))
done
if [ "$COUNT" != 1 ]; then
    echo "fetch-xphage: expected exactly one xphage-*-$TRIPLE.$EXT in $TAG, found $COUNT" >&2
    ls -la "$TMP" >&2 || true
    exit 1
fi
NAME=$(basename "$ARCHIVE")
[ -f "$TMP/SHA256SUMS" ] || die "SHA256SUMS missing from $TAG download"

EXPECTED=$(awk -v f="$NAME" '{ n=$2; sub(/^\*/, "", n); if (n == f) print $1 }' "$TMP/SHA256SUMS")
[ -n "$EXPECTED" ] || {
    echo "fetch-xphage: $NAME is not listed in $TAG SHA256SUMS" >&2
    cat "$TMP/SHA256SUMS" >&2
    exit 1
}
if command -v sha256sum >/dev/null 2>&1; then
    ACTUAL=$(sha256sum "$ARCHIVE" | awk '{print $1}')
elif command -v shasum >/dev/null 2>&1; then
    ACTUAL=$(shasum -a 256 "$ARCHIVE" | awk '{print $1}')
elif command -v python3 >/dev/null 2>&1; then
    ACTUAL=$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$ARCHIVE")
elif command -v openssl >/dev/null 2>&1; then
    ACTUAL=$(openssl dgst -sha256 "$ARCHIVE" | awk '{print $NF}')
else
    die "no sha256sum/shasum/python3/openssl available to verify $NAME"
fi
if [ "$ACTUAL" != "$EXPECTED" ]; then
    echo "fetch-xphage: CHECKSUM MISMATCH for $NAME" >&2
    echo "  SHA256SUMS: $EXPECTED" >&2
    echo "  downloaded: $ACTUAL" >&2
    exit 1
fi
log "$NAME checksum verified ($ACTUAL)"

mkdir -p "$DEST"
if [ "$EXT" = "tar.gz" ]; then
    if command -v tar >/dev/null 2>&1; then
        tar -xzf "$ARCHIVE" -C "$DEST" --strip-components=1
    elif command -v python3 >/dev/null 2>&1; then
        log "tar missing; extracting with python3 tarfile"
        python3 - "$ARCHIVE" "$DEST" <<'PYEOF'
import sys, tarfile
archive, dest = sys.argv[1], sys.argv[2]
with tarfile.open(archive) as tf:
    for m in tf.getmembers():
        parts = m.name.split("/", 1)
        if len(parts) < 2 or not parts[1]:
            continue
        m.name = parts[1]
        tf.extract(m, dest)
PYEOF
    else
        die "neither tar nor python3 available to extract $NAME"
    fi
else
    mkdir -p "$TMP/extract"
    if command -v unzip >/dev/null 2>&1; then
        unzip -q "$ARCHIVE" -d "$TMP/extract"
    elif command -v python3 >/dev/null 2>&1; then
        log "unzip missing; extracting with python3 zipfile"
        python3 -m zipfile -e "$ARCHIVE" "$TMP/extract"
    elif command -v tar >/dev/null 2>&1; then
        # bsdtar (incl. Windows' System32 tar.exe) reads zip;
        # GNU tar does not and will fail loudly here.
        log "unzip missing; extracting with tar"
        tar -xf "$ARCHIVE" -C "$TMP/extract"
    else
        die "no unzip/python3/tar available to extract $NAME"
    fi
    # Expected layout is one top-level <archive-name>/ dir;
    # accept a lone top-level dir of any name, or the tree
    # unpacked flat, but nothing else.
    TOP="$TMP/extract/${NAME%.zip}"
    if [ ! -d "$TOP" ]; then
        if [ -d "$TMP/extract/bin" ]; then
            TOP="$TMP/extract"
        else
            TOP=""
            for d in "$TMP/extract"/*/; do
                [ -d "$d" ] || continue
                if [ -n "$TOP" ]; then TOP=""; break; fi
                TOP=${d%/}
            done
        fi
    fi
    [ -n "$TOP" ] && [ -d "$TOP" ] || {
        echo "fetch-xphage: $NAME does not contain the expected top-level ${NAME%.zip}/ directory" >&2
        ls -la "$TMP/extract" >&2 || true
        exit 1
    }
    cp -R "$TOP"/. "$DEST"/
fi

# The extracted tree must be a usable XPHAGE_HOME.
case "$TRIPLE" in
    *windows*) BIN="$DEST/bin/xphage.exe" ;;
    *)         BIN="$DEST/bin/xphage" ;;
esac
for p in "$BIN" "$DEST/library" "$DEST/xprt/libxprt.a"; do
    [ -e "$p" ] || die "extracted archive is missing $p"
done
chmod +x "$BIN" 2>/dev/null || true
VERSION=$(cat "$DEST/VERSION" 2>/dev/null || echo unknown)
log "XPhage $VERSION ($TAG, $TRIPLE) ready at $DEST"
ls -la "$DEST" "$DEST/bin"
