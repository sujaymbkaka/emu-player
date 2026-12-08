# Emu Player user analytics dashboard

Aggregate counts are public. Online/offline lists with user names and email
addresses require an approved Supabase admin account to sign in.

- **Total users:** all registered Supabase Auth users.
- **Active users:** signed-in users who used an app build with activity tracking
  in the last 30 days.
- **Online now:** signed-in users whose foreground app sent a heartbeat in the
  last 2 minutes. The app sends a heartbeat every 45 seconds while foregrounded.
- **Offline now:** total registered users minus online users.

## Set up Supabase

1. Make sure the admin account exists in Supabase Auth, then run
   `supabase/user_analytics.sql` in the Supabase SQL Editor. The SQL approves
   the configured admin email if that account exists.
2. Sign in on the website with that account to view user lists.
3. Publish and install the Android build so signed-in users start sending
   activity heartbeats. Older app versions do not send them.

The public metrics RPC returns aggregate counts only. The activity table and
admin allowlist are not directly readable by clients. A protected RPC returns
names and emails only to approved dashboard admins. The app can only update
its own timestamp through an authenticated RPC.

## Build and publish the website

Build the dashboard (rather than the music player web entry point):

```powershell
flutter build web --target=lib/web_dashboard.dart --dart-define-from-file=dart_defines.json
```

Then publish it to the existing Emu Player Firebase Hosting site:

```powershell
firebase deploy --only hosting --project emu-player
```

The hosting URL is `https://emu-player.web.app`.
