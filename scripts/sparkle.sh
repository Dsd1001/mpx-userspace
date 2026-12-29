#!/usr/bin/env bash
# Downloads Sparkle once, checks it, and prints the folder it is in.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
VERSION=2.10.0
SHA256=c2bf58aa8387266ac179357b1415d6f2635f044da8be41042af32425dae6da0c
VENDOR=${MPX_BUILD_DIR:-$ROOT/build}/vendor
DIR=$VENDOR/sparkle-$VERSION
if [[ ! -d $DIR ]]; then
    mkdir -p "$VENDOR"
    archive=$(mktemp "$VENDOR/sparkle.XXXXXX")
    stage=$(mktemp -d "$VENDOR/stage.XXXXXX")
    trap 'rm -rf "$archive" "$stage"' EXIT
    curl -fsSL --retry 3 "https://github.com/sparkle-project/Sparkle/releases/download/$VERSION/Sparkle-$VERSION.tar.xz" -o "$archive"
    [[ $(shasum -a 256 "$archive" | cut -d' ' -f1) == "$SHA256" ]] || { echo "Sparkle checksum mismatch" >&2; exit 1; }
    tar -xJf "$archive" -C "$stage" ./Sparkle.framework ./LICENSE ./bin/sign_update
    mv "$stage" "$DIR"
fi
echo "$DIR"
