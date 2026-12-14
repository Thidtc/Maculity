#!/bin/bash
set -eu
cd "$(dirname "$0")"
swift build -c release
app=".build/Maculity.app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources"
swift -module-cache-path .build/IconModuleCache Scripts/RenderIcon.swift
iconutil -c icns .build/Maculity.iconset -o "$resources/Maculity.icns"
cp Assets/MenuToolbox.svg "$resources/"
cp "$(swift build -c release --show-bin-path)/Maculity" "$app/Contents/MacOS/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIconFile</key><string>Maculity.icns</string>
<key>CFBundleExecutable</key><string>Maculity</string>
<key>CFBundleIdentifier</key><string>local.maculity.app</string>
<key>CFBundleName</key><string>Maculity</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign "${MACULITY_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
