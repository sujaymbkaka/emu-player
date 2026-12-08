EMU PLAYER — ANDROID LAUNCHER ICON FIX

Included files:
- pubspec.yaml (adds flutter_launcher_icons config; keeps version 1.0.3+4 and existing dependencies)
- assets/app_icon.png (converted to a genuine PNG from the uploaded icon file)
- android/app/src/main/AndroidManifest.xml (your original manifest; it already references @mipmap/ic_launcher)
- assets/images/ (the two other supplied images, preserved)

HOW TO APPLY
1. Back up your full Flutter project.
2. Copy/merge these files into the root of your existing project, keeping the same folder paths. Do not replace your entire android folder; only compare/use the included manifest if needed.
3. From the project root run:

   flutter pub get
   dart run flutter_launcher_icons
   flutter clean
   flutter build apk --release

4. Install the newly built APK and check the app drawer/home screen.
5. Upload THAT new APK to the website's download location, replacing the old APK.

IMPORTANT
- The manifest already contains android:icon="@mipmap/ic_launcher", so no manifest edit is required for the launcher icon.
- Keep applicationId/package ID com.emuplayer.app unchanged.
- Keep version 1.0.3+4 unless you intentionally decide to release a new version.
- Existing installed app may need an update/reinstall to refresh the launcher icon; do not uninstall if you need to preserve local app data. Test an update install first.
- This patch only configures/generates launcher icons. It does not build an APK.
