# Emu Player — Complete Firebase Auth source

Features included: email/password sign-up and login, Google sign-in, password reset email,
profile display-name update, password update, logout, account deletion, and automatic
session restoration.

## A. Create the Flutter project first

Open PowerShell in `D:\FlutterProjects` and run:

```powershell
flutter create emu_player_auth
cd emu_player_auth
```

Copy the `lib` folder and `pubspec.yaml` from this ZIP into this new folder and replace
the generated files. The folder you run commands from MUST contain `pubspec.yaml`.

## B. Install dependencies

```powershell
flutter pub get
```

## C. Connect Firebase

Run from the project root:

```powershell
dart pub global activate flutterfire_cli
flutterfire configure
```


If `flutterfire` is not recognized in PowerShell, run:

```powershell
& "$env:LOCALAPPDATA\Pub\Cache\bin\flutterfire.bat" configure
```

## D. Enable providers

Firebase Console → Authentication → Get started → Sign-in method:
1. Enable Email/Password.
2. Enable Google.

## E. Google Android setup

Firebase Console → Project settings → Your Android app:
1. Add SHA-1 and SHA-256 debug fingerprints.
2. In project terminal run:

```powershell
cd android
.\gradlew signingReport
```

3. Copy SHA-1 and SHA-256 from the `debug` variant into Firebase Console.
4. Download the updated `google-services.json` and put it at `android/app/google-services.json`.
5. Go back to project root and run `flutterfire configure` again if needed.

## F. Run

```powershell
flutter run
```

## Notes

- 
