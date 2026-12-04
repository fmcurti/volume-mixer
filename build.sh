#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build 'Volume Mixer.app/Contents/MacOS'
SDK="$(xcrun --show-sdk-path)"
xcrun clang -O2 -isysroot "$SDK" -mmacosx-version-min=14.2 -c Source/AudioRender.c -o build/AudioRender.o
xcrun swiftc -O -sdk "$SDK" -target arm64-apple-macos14.2 -import-objc-header Source/AudioRender.h Source/Audio.swift Source/Main.swift build/AudioRender.o -framework CoreAudio -framework AppKit -framework SwiftUI -o 'Volume Mixer.app/Contents/MacOS/VolumeMixer'
cp Info.plist 'Volume Mixer.app/Contents/Info.plist'
codesign --force --sign - 'Volume Mixer.app'
printf 'Built Volume Mixer.app\n'
