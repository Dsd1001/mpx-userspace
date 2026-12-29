#!/usr/bin/env bash
# Builds the static Linux client and Landing for amd64 and arm64 into dist/.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
GO=${GO:-go}
COMMIT=$(git -C "$ROOT" describe --always --dirty --abbrev=12 --exclude='*')
mkdir -p "$ROOT/dist"
cd "$ROOT/engine"
for name in mpx-client mpx-landing; do
    for arch in amd64 arm64; do
        CGO_ENABLED=0 GOOS=linux GOARCH=$arch "$GO" build -trimpath -buildvcs=false \
            -ldflags="-s -w -X github.com/Dsd1001/mpx-userspace/engine/multipath.SourceID=$COMMIT" -o "$ROOT/dist/$name-linux-$arch" "./cmd/$name"
    done
done
cd "$ROOT/dist"
for file in mpx-client-linux-* mpx-landing-linux-*; do
    [[ $file == *.sha256 ]] || (if command -v sha256sum >/dev/null; then sha256sum "$file"; else shasum -a 256 "$file"; fi) | tee "$file.sha256"
done
