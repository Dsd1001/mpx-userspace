# Building

Needs Go 1.25 or later and a Git checkout. Results go to `dist/`, for Windows to `windows/build/bin/`.

| Target | On | Command |
|---|---|---|
| Linux client, exit and install script | Linux, macOS | `scripts/build-linux.sh` |
| macOS app | macOS with Xcode or its command line tools | `scripts/build-macos.sh` |
| Windows app and installer | Windows with NSIS | `windows\build.ps1` |

`scripts/build-macos.sh` signs ad-hoc unless `MPX_SIGN_IDENTITY` is set. If the checkout is in a folder that a cloud service syncs, set `MPX_BUILD_DIR` to a folder outside it, because codesign refuses such files.

## Tests

```sh
(cd engine && go vet ./... && go test ./...)
python3 tests/macos/run.py [OUTPUT_DIR]     # macOS; also writes pictures of the app
cd windows; go test .                       # Windows
```

The tests use loopback addresses only and do not touch an installed app, the Keychain or its preferences. GitHub Actions also runs `dist/install.sh` on Ubuntu: install, check and uninstall.

## Layout

```text
engine/multipath         the MPX/4 transport
engine/cmd/mpx-client    client engine: the Linux client, and inside both desktop apps
engine/cmd/mpx-landing   exit program and its installer
macos/                   SwiftUI app
windows/                 Wails app
scripts/install.sh       template of the exit's install script; build-linux.sh fills in version and checksums
```

## Releases

1. Set the version in `VERSION`, `macos/Info.plist` (also raise `CFBundleVersion`), `windows/wails.json`, `windows/build/windows/info.json` and `engine/multipath/protocol.go`.
2. Build everything and copy the Windows installer to `dist/`.
3. `dist/install.sh` holds the checksums of the exit programs built with it; publish them together, from the same build. The command in the README and the tutorial works only once they are in the latest release.
4. On macOS, run `MPX_UPDATE_KEY=/path/to/key scripts/sign-release.sh`.
5. Publish the files of `dist/` as release `vVERSION`. Installed apps read `appcast.xml` and `windows-update.json` from the latest release.

The update key is an Ed25519 key made with Sparkle's `generate_keys`. A fork needs its own: put the public half in `macos/Info.plist` and `windows/main.go`, and change the repository address there and in `windows/update.go`.
