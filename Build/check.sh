#!/bin/bash
set -eo pipefail
cd "$(dirname "$0")/.."
source ~/.local/share/swiftly/env.sh
export SDK=$HOME/ios-build/interfaces/iPhoneOS27.1.sdk
swiftc -F "$SDK/System/Cryptexes/OS/System/Library/Frameworks" -resource-dir $HOME/ios-build/res -sdk "$SDK" -target arm64-apple-ios18.0 -swift-version 5 -parse-as-library -module-name Wave -typecheck Sources/*.swift
