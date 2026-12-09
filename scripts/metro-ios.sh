#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
sdk_bundle="${METROSCOPE_DARWIN_SDK:-$HOME/.swiftpm/swift-sdks/darwin.artifactbundle}"
sdk_settings="$sdk_bundle/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk/SDKSettings.json"
if [[ ! -r "$sdk_settings" ]]; then
    echo "Missing iPhoneOS SDK settings at $sdk_settings" >&2
    exit 1
fi

export METROSCOPE_IOS_SDK_VERSION
METROSCOPE_IOS_SDK_VERSION=$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["Version"])' "$sdk_settings")
exec xtool dev "$@"
