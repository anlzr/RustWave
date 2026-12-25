#!/bin/bash
set -eo pipefail
cd "$(dirname "$0")/.."
source ~/.local/share/swiftly/env.sh
export SDK=$HOME/ios-build/interfaces/iPhoneOS27.1.sdk
swiftc -F "$SDK/System/Cryptexes/OS/System/Library/Frameworks" -resource-dir $HOME/ios-build/res -sdk "$SDK" -target arm64-apple-ios18.0 -swift-version 5 -parse-as-library -module-name Wave -whole-module-optimization -O -emit-object Sources/*.swift -o ~/ios-build/Wave.o
clang -target arm64-apple-ios18.0 -isysroot "$SDK" -O2 -c Build/Availability.m -o ~/ios-build/WaveCheck.o && /usr/bin/ld64.lld-18 -arch arm64 -platform_version ios 18.0 27.1 -syslibroot "$HOME/ios-build/iosstub" -L"$HOME/ios-build/iosstub/usr/lib/swift" -rpath /usr/lib/swift -no_adhoc_codesign -o ~/ios-build/Wave ~/ios-build/Wave.o -lSystem -lobjc -framework SwiftUI -framework Foundation -framework QuartzCore -framework UIKit -framework CoreText -F"$HOME/ios-build/iosstub/System/Cryptexes/OS/System/Library/Frameworks" -framework WebKit -framework AVKit -framework Security -framework AVFoundation -framework AVFAudio -framework MediaPlayer -framework CoreMedia -framework UniformTypeIdentifiers ~/ios-build/WaveCheck.o
python3 Build/package.py ~/ios-build/Wave
