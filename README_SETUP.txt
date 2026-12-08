EMU PLAYER — OFFICIAL YOUTUBE INTEGRATION

Files:
1. home_screen.dart -> replace lib/screens/home_screen.dart
2. youtube_screen.dart -> add as lib/screens/youtube_screen.dart
3. pubspec.yaml -> replace project root pubspec.yaml

What this adds:
- Existing Watch tab becomes YouTube search.
- Searches YouTube Data API v3 for embeddable videos only.
- Opens videos in the official YouTube IFrame player.
- Existing offline music, playlists and mini-player code is preserved.

Configure your VS Code .vscode/launch.json args with:
"--dart-define=YOUTUBE_API_KEY=YOUR_API_KEY"
"--dart-define=YOUTUBE_ANDROID_SHA1=YOUR_DEBUG_SHA1"

Keep your existing SUPABASE_URL and SUPABASE_ANON_KEY args too.
Use SHA-1 from signingReport. It is accepted with or without colon separators.
Do not commit launch.json or share the API key publicly.

Google Cloud:
- API restriction: YouTube Data API v3
- Android app restriction: com.emuplayer.app + matching debug SHA-1
- Request sends X-Android-Package and X-Android-Cert headers.

After copying:
flutter clean
flutter pub get
flutter analyze
flutter run

Notes:
- Search uses YouTube Data API search.list (quota cost 1 unit per search).
- Official embedded player is used; no audio extraction.
- YouTube background audio is not provided by this implementation.
- Android app-restricted API key is still extractable from a distributed app; restrictions reduce abuse but are not a substitute for a backend proxy in production.
- This code has not been compiled against your local project/device in this environment.
