set -euo pipefail
swift build -c release --arch arm64 --arch x86_64
rm -rf dist; A=dist/FRAME.app/Contents; mkdir -p $A/MacOS $A/Resources FRAME.iconset
cp .build/apple/Products/Release/FRAME $A/MacOS/
swift icon.swift
for s in 16 32 128 256 512; do
  sips -z $s $s icon.png --out FRAME.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) icon.png --out FRAME.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns FRAME.iconset -o $A/Resources/FRAME.icns
cat > $A/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>FRAME</string>
<key>CFBundleIdentifier</key><string>app.frame.livephoto</string>
<key>CFBundleName</key><string>FRAME</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleIconFile</key><string>FRAME</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSPhotoLibraryAddUsageDescription</key><string>FRAME saves your Live Photos to your library.</string>
</dict></plist>
P
codesign --force --sign - dist/FRAME.app
ln -s /Applications dist/Applications
hdiutil create -volname FRAME -srcfolder dist -ov -format UDZO FRAME.dmg
