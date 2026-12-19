#!/usr/bin/env bash
# Choose the same optional package as Package.swift when generating the app.
set -euo pipefail
cd "$(dirname "$0")/.."
spec=App/project.yml
if [[ -f Vendor/bluetooth-messaging/Package.swift ]]; then
    spec=App/project-mesh.yml
fi
echo "Generating loopl using $spec"
exec xcodegen generate -s "$spec" "$@"
