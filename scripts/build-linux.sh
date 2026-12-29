#!/usr/bin/env bash
# Builds the static Linux client and Landing for amd64 and arm64 into dist/,
# and the install script with their checksums.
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
hash() { cut -d' ' -f1 "mpx-landing-linux-$1.sha256"; }
sed -e "s/@@VERSION@@/$(cat "$ROOT/VERSION")/" -e "s/@@SHA256_amd64@@/$(hash amd64)/" -e "s/@@SHA256_arm64@@/$(hash arm64)/" \
    "$ROOT/scripts/install.sh" > install.sh
chmod 755 install.sh
bash -n install.sh
