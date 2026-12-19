#!/usr/bin/env bash
# Copy just the pinned Swift package from an authorized local SDK checkout.
# This never fetches a repository, updates the input checkout or changes its visibility.
set -euo pipefail
if [[ $# != 1 ]]; then
    echo "Usage: $0 /path/to/bluetooth-messaging" >&2
    exit 2
fi
checkout=$(cd "$1" && pwd -P)
revision=826d703c2a8875c4f697b96a244cb089127adb65
cd "$(dirname "$0")/.."
dest=Vendor/bluetooth-messaging
git -C "$checkout" cat-file -e "$revision^{commit}" || {
    echo "Your Bluetooth SDK checkout needs commit $revision." >&2
    exit 1
}
git check-ignore -q -- "$dest/Package.swift" || {
    echo "The SDK must stay in the ignored Vendor directory." >&2
    exit 1
}
mkdir -p Vendor
temp=$(mktemp -d Vendor/.mesh.XXXXXXXX)
trap 'if [[ -d "$temp" ]]; then rm -r "$temp"; fi' EXIT
git -C "$checkout" archive "$revision" Package.swift LICENSE core swift | tar -x -C "$temp"
test -s "$temp/swift/Sources/BluetoothMessaging/Messenger.swift"
echo "$revision" > "$temp/.revision"
if [[ -e "$dest" ]]; then
    # Xcode writes workspace state under .swiftpm when resolving a local package.
    if ! diff -qr -x .swiftpm -x .build -x .DS_Store "$temp" "$dest" >/dev/null; then
        echo "$dest already exists and differs. Move it aside before preparing another SDK." >&2
        exit 1
    fi
else
    mv "$temp" "$dest"
fi
echo "Bluetooth SDK ready at $revision. Use scripts/generate-app.sh to include Share on Mesh."
