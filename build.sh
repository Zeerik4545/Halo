#!/bin/zsh
# Builds Halo.app, installs it to /Applications and relaunches it.
set -e
cd "$(dirname "$0")"
swift build -c release
APP=Halo.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp AppIcon.icns $APP/Contents/Resources/
cp Resources/Circles.svg $APP/Contents/Resources/
cp .build/release/Halo $APP/Contents/MacOS/
cp .build/release/HaloHook $APP/Contents/MacOS/halo-hook
cat > $APP/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Halo</string>
  <key>CFBundleDisplayName</key><string>Halo</string>
  <key>CFBundleIdentifier</key><string>local.halo</string>
  <key>CFBundleExecutable</key><string>Halo</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Halo shows and controls what's playing in Spotify and Music.</string>
  <key>NSCameraUsageDescription</key><string>Halo shows a mirror preview from your camera.</string>
  <key>NSCalendarsFullAccessUsageDescription</key><string>Halo shows your next calendar event in the notch.</string>
</dict></plist>
PLIST
codesign --force --sign - $APP

# Install: quit the running copy, replace /Applications copy, relaunch
pkill -x Halo && sleep 1 || true
rm -rf /Applications/$APP
mv $APP /Applications/
open /Applications/$APP
echo "Installed and launched /Applications/$APP"
