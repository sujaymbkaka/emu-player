# Emu Player

Emu Player is an offline-first Flutter music player with Supabase authentication and playlists, a Watch section, Android media controls, and user-selectable appearance settings.

## Setup
1. Create a project at https://supabase.com/dashboard.
2. In Project Settings > API, copy Project URL and anon/publishable key.
3. In Authentication > Providers, enable Email and Google. Configure Google OAuth client credentials in Supabase.
4. In Authentication > URL Configuration, add redirect URL: `com.emuplayer.app://login-callback/`
5. Run `supabase/schema.sql` in Supabase SQL Editor. It creates the user playlists table and row-level security policies.
6. In PowerShell, from project root:
   ```powershell
   flutter create --platforms=android .
   flutter pub get
   flutter run --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLIC_ANON_KEY
   ```
   If Flutter asks about overwriting files, do not overwrite `lib` or the included Android app files.
7. Ensure Android namespace and applicationId are both `com.emuplayer.app` in `android/app/build.gradle` or `.kts`.

## Startup
- The app opens directly after its theme and playback services initialize; no Flutter splash screen is shown.
- The offline music player starts even when `SUPABASE_URL` and `SUPABASE_ANON_KEY` are not supplied. Email/Google sign-in and cloud playlists become available when those values are configured as shown above.
- If the required playback service fails to initialize, the app displays an error with a retry option.
- Debug launches restore the default Android launcher alias so Flutter tooling can start the activity consistently. Alternate launcher icons remain available in release builds.

## Security
Never put the Supabase `service_role` key in a mobile app. Only use the anon/publishable key.

## Personalization and Android playback
- Dark, light, and AMOLED themes, persisted accent/background/card colors, dynamic album-art colors, and player background animation/battery-saving options.
- The full-screen Live Visualizer uses Android's `Visualizer` effect on the existing `just_audio` session. It requests `RECORD_AUDIO` only when opened; it does not record or save microphone audio. Device/effect support varies, and no synthetic spectrum is shown when capture is unavailable.
- Music Cleaner reuses the MediaStore music index to report storage, likely/exact duplicates, missing artwork, and inaccessible or invalid files. It never deletes automatically; duplicate removal requires explicit selection, confirmation, and Android authorization. Artwork is not downloaded.
- Android launcher icon aliases (default, purple, blue, AMOLED).
- One `audio_service` handler owns the existing `just_audio` player and exposes local songs, artists, albums, and user playlists to Android media clients.
- Lock-screen, notification, and Bluetooth media-button controls use the same media session. Android 13+ notification permission can be requested from Settings.
- Android home-screen widgets provide compact, standard, and expanded layouts with playback controls and track metadata.
- Android Auto uses the media browsing service; access in production depends on Google/Android Auto app eligibility, release requirements, and a compatible vehicle or test unit.

## Android verification notes
Run `flutter pub get`, `flutter analyze`, `flutter test`, and `flutter build apk --debug`.
Launcher icon switching, widget pinning and playback, notification permissions, lock-screen behavior, headset events, and Android Auto browsing should be checked on a physical Android device. Android Auto availability must not be inferred from a successful APK build.
Also check visualizer permission denial and audio-session capture, plus cleaner scan results and MediaStore deletion, on a physical Android device.
