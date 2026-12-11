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
# Requires: gh (authenticated via $GH_TOKEN in CI), tar or
# unzip, and sha256sum or shasum or python3 for the checksum.
# The extracted tree is the release layout:
#   <dest>/bin/xphage(.exe)  <dest>/library/  <dest>/xprt/
# i.e. <dest> is a ready-made XPHAGE_HOME.
set -eu

TRIPLE=${1:?usage: fetch-xphage.sh <triple> <dest-dir>}
DEST=${2:?usage: fetch-xphage.sh <triple> <dest-dir>}
REPO=xphage-lang/XPhage

command -v gh >/dev/null 2>&1 || {
    echo "fetch-xphage: gh CLI not found (needed to download the latest $REPO release)" >&2
    exit 1
}

case "$TRIPLE" in
    *windows*) EXT=zip ;;
    *)         EXT=tar.gz ;;
esac

TMP=$(mktemp -d "${TMPDIR:-/tmp}/fetch-xphage.XXXXXX")
trap 'rm -rf "$TMP"' EXIT INT TERM

TAG=$(gh release view --repo "$REPO" --json tagName --jq .tagName) || {
    echo "fetch-xphage: cannot determine the latest $REPO release" >&2
    exit 1
}
[ -n "$TAG" ] || {
    echo "fetch-xphage: latest $REPO release lookup returned no tag" >&2
    exit 1
}
echo "fetch-xphage: latest $REPO release is $TAG; fetching $TRIPLE archive"

gh release download "$TAG" --repo "$REPO" \
    --pattern "xphage-*-$TRIPLE.$EXT" \
    --pattern "SHA256SUMS" \
    --dir "$TMP" || {
    echo "fetch-xphage: download of xphage-*-$TRIPLE.$EXT / SHA256SUMS from $TAG failed" >&2
    exit 1
}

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
[ -f "$TMP/SHA256SUMS" ] || {
    echo "fetch-xphage: SHA256SUMS missing from $TAG download" >&2
    exit 1
}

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
else
    echo "fetch-xphage: no sha256sum/shasum/python3 available to verify $NAME" >&2
    exit 1
fi
if [ "$ACTUAL" != "$EXPECTED" ]; then
    echo "fetch-xphage: CHECKSUM MISMATCH for $NAME" >&2
    echo "  SHA256SUMS: $EXPECTED" >&2
    echo "  downloaded: $ACTUAL" >&2
    exit 1
fi
echo "fetch-xphage: $NAME checksum verified ($ACTUAL)"

mkdir -p "$DEST"
if [ "$EXT" = "tar.gz" ]; then
    tar -xzf "$ARCHIVE" -C "$DEST" --strip-components=1
else
    command -v unzip >/dev/null 2>&1 || {
        echo "fetch-xphage: unzip not found (needed for $NAME)" >&2
        exit 1
    }
    mkdir -p "$TMP/extract"
    unzip -q "$ARCHIVE" -d "$TMP/extract"
    TOP="$TMP/extract/${NAME%.zip}"
    [ -d "$TOP" ] || {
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
    [ -e "$p" ] || {
        echo "fetch-xphage: extracted archive is missing $p" >&2
        exit 1
    }
done
chmod +x "$BIN" 2>/dev/null || true
VERSION=$(cat "$DEST/VERSION" 2>/dev/null || echo unknown)
echo "fetch-xphage: XPhage $VERSION ($TAG, $TRIPLE) ready at $DEST"
