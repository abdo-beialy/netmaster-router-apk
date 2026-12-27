#!/usr/bin/env bash
set -euo pipefail

echo "▶ Installing dependencies..."
flutter pub get

echo "▶ Running tests..."
flutter test

echo "▶ Building release APK..."
flutter build apk --release

mkdir -p releases
cp build/app/outputs/flutter-apk/app-release.apk releases/NetMaster-latest.apk

echo "✅ Done! APK ready at: releases/NetMaster-latest.apk"
ls -lh releases/NetMaster-latest.apk
