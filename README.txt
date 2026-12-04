VOLUME MIXER — local Mac build, version 0.1

GET STARTED
Open Volume Mixer.app. Its three-slider icon appears in the menu bar.
Click Enable mixer, play audio in an app, then adjust that app's slider.
Allow System Audio Recording when macOS asks. If needed, enable Volume
Mixer under System Settings > Privacy & Security > Screen & System Audio
Recording, quit and reopen the app, and try again.

Controls: individual 0–100% volume, mute, saved volume settings, app search,
reset levels, refresh/retry, and bypass. Bypass and Quit release all audio
routes and restore normal playback. Enable the mixer again after sleep.
The mixer starts bypassed each launch. Mute selections are not persisted.
At 100% unmuted, apps play directly without a mixer route.

REQUIREMENTS AND LIMITS
Apple Silicon Mac; macOS 14.2 or newer. Built locally on macOS 15.8.3.
Supports stereo 32-bit floating-point outputs, including common speaker
and headphone configurations. Multichannel and mono outputs are rejected.
Uses your system's default output and refreshes routing when it changes.
Apps with their own explicit output routing, protected audio, Bluetooth
profile changes, and unusual audio interfaces require additional testing.
Browser tabs share their browser's control; some helper processes may
appear separately. Only apps registered with Core Audio appear.

This is a locally ad-hoc-signed development build, not a notarized release.
No driver installation, network access, file recording, or microphone
capture is implemented. Hardware input streams are disabled for each mixer
callback; the app reads only the process tap. Core Audio's tap/aggregate
pipeline adds some latency. Use bypass if playback is interrupted.
A successful route setup does not prove permission was granted: if an app
becomes silent unexpectedly, bypass, check audio permission, then retry.

BUILD
Run ./build.sh from this folder (Xcode Command Line Tools / Swift 6).
Source is included under Source/. The C audio callback uses atomic gain
updates, bounded buffer reads, and a short gain ramp to reduce clicks.

TEST
xcrun clang -g -fsanitize=address,undefined -I Source Source/AudioRender.c Tests/AudioRenderTests.c -framework CoreAudio -o build/audio-tests
./build/audio-tests

Read-only audio discovery diagnostic:
"Volume Mixer.app/Contents/MacOS/VolumeMixer" --diagnose

Audio routing uses Apple's Core Audio process taps:
https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps

VERIFICATION ON THIS MAC
Build and ad-hoc signature verification passed. Audio renderer tests passed
under AddressSanitizer and UndefinedBehaviorSanitizer. Read-only discovery
found the current output and registered audio apps. The menu-bar process
launched and stayed running in bypass mode. Automated visual inspection
timed out. Live permission-granted playback, audible gain, device changes,
and latency have not yet been verified end to end.
