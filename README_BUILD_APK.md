# TG SMART TECHNOLOGY — Android APK Build Guide

This is a **100% offline Flutter project** (no `INTERNET` permission in `AndroidManifest.xml`).

## Build Real APK Without a PC (Free via GitHub Actions)
1. Create a free GitHub account on your phone browser.
2. Create a new repository (e.g. `tg-smart-tech-app`) and upload all files from this ZIP.
3. Open the **Actions** tab → run **Build TG SMART TECHNOLOGY APK**.
4. Wait ~3–5 minutes → download **`TG_SMART_TECHNOLOGY_APK`** (`app-release.apk`) and install it on your Android phone!

## Build With PC (Flutter Installed)
```bash
flutter create . --org com.tgsmarttech
flutter pub get
flutter build apk --release
```
Output APK: `build/app/outputs/flutter-apk/app-release.apk`
