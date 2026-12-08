package com.emuplayer.app;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.os.Bundle;
import android.view.View;
import android.widget.RemoteViews;

import com.ryanheise.audioservice.MediaButtonReceiver;

public class EmuMusicWidgetProvider extends AppWidgetProvider {
    public static final String PREFERENCES = "emu_widget_state";
    public static final String KEY_TITLE = "title";
    public static final String KEY_ARTIST = "artist";
    public static final String KEY_PLAYING = "playing";
    public static final String KEY_ARTWORK = "artwork";
    public static final String KEY_POSITION = "position";
    public static final String KEY_DURATION = "duration";

    private static final String ACTION_PREVIOUS = "com.emuplayer.app.widget.PREVIOUS";
    private static final String ACTION_PLAY_PAUSE = "com.emuplayer.app.widget.PLAY_PAUSE";
    private static final String ACTION_NEXT = "com.emuplayer.app.widget.NEXT";

    @Override
    public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        for (int id : ids) updateOne(context, manager, id);
    }

    @Override
    public void onAppWidgetOptionsChanged(
            Context context,
            AppWidgetManager manager,
            int appWidgetId,
            Bundle newOptions) {
        updateOne(context, manager, appWidgetId);
    }

    @Override
    public void onReceive(Context context, Intent intent) {
        super.onReceive(context, intent);
        String action = intent.getAction();
        if (ACTION_PREVIOUS.equals(action)) {
            sendMediaKey(context, android.view.KeyEvent.KEYCODE_MEDIA_PREVIOUS);
        } else if (ACTION_PLAY_PAUSE.equals(action)) {
            sendMediaKey(context, android.view.KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE);
        } else if (ACTION_NEXT.equals(action)) {
            sendMediaKey(context, android.view.KeyEvent.KEYCODE_MEDIA_NEXT);
        }
    }

    public static void setArtwork(Context context, Bitmap bitmap) {
        java.io.ByteArrayOutputStream output = new java.io.ByteArrayOutputStream();
        bitmap.compress(Bitmap.CompressFormat.PNG, 100, output);
        context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_ARTWORK, android.util.Base64.encodeToString(
                        output.toByteArray(), android.util.Base64.NO_WRAP))
                .apply();
    }

    public static void updateAll(Context context) {
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        ComponentName provider = new ComponentName(context, EmuMusicWidgetProvider.class);
        int[] ids = manager.getAppWidgetIds(provider);
        for (int id : ids) updateOne(context, manager, id);
    }

    private static void updateOne(Context context, AppWidgetManager manager, int id) {
        Bundle options = manager.getAppWidgetOptions(id);
        int width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0);
        int height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0);
        int layout = width >= 220 && height >= 100
                ? R.layout.emu_music_widget_expanded
                : width >= 180
                    ? R.layout.emu_music_widget_standard
                    : R.layout.emu_music_widget_compact;
        RemoteViews views = new RemoteViews(context.getPackageName(), layout);

        android.content.SharedPreferences prefs =
                context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE);
        String title = prefs.getString(KEY_TITLE, "Emu Player");
        String artist = prefs.getString(KEY_ARTIST, "Choose music to play");
        boolean playing = prefs.getBoolean(KEY_PLAYING, false);
        long position = prefs.getLong(KEY_POSITION, 0);
        long duration = prefs.getLong(KEY_DURATION, 0);
        views.setTextViewText(R.id.emu_widget_title, title);
        views.setTextViewText(R.id.emu_widget_artist, artist);
        views.setImageViewResource(
                R.id.emu_widget_play,
                playing ? android.R.drawable.ic_media_pause : android.R.drawable.ic_media_play);

        String encodedArtwork = prefs.getString(KEY_ARTWORK, null);
        if (encodedArtwork != null) {
            try {
                byte[] bytes = android.util.Base64.decode(encodedArtwork, android.util.Base64.DEFAULT);
                Bitmap artwork = BitmapFactory.decodeByteArray(bytes, 0, bytes.length);
                if (artwork != null) views.setImageViewBitmap(R.id.emu_widget_artwork, artwork);
            } catch (IllegalArgumentException error) {
                android.util.Log.w("EmuPlayer", "Stored widget artwork is invalid.", error);
                views.setImageViewResource(R.id.emu_widget_artwork, R.mipmap.ic_launcher);
            }
        } else {
            views.setImageViewResource(R.id.emu_widget_artwork, R.mipmap.ic_launcher);
        }

        views.setOnClickPendingIntent(
                R.id.emu_widget_previous,
                widgetAction(context, ACTION_PREVIOUS, 1));
        views.setOnClickPendingIntent(
                R.id.emu_widget_play,
                widgetAction(context, ACTION_PLAY_PAUSE, 2));
        views.setOnClickPendingIntent(
                R.id.emu_widget_next,
                widgetAction(context, ACTION_NEXT, 3));
        Intent launchIntent = new Intent(context, MainActivity.class);
        PendingIntent openApp = PendingIntent.getActivity(
                context,
                4,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        views.setOnClickPendingIntent(R.id.emu_widget_root, openApp);
        views.setViewVisibility(
                R.id.emu_widget_progress,
                layout == R.layout.emu_music_widget_expanded ? View.VISIBLE : View.GONE);
        if (layout == R.layout.emu_music_widget_expanded) {
            int progress = duration <= 0
                    ? 0
                    : (int) Math.min(1000, position * 1000 / duration);
            views.setProgressBar(R.id.emu_widget_progress, 1000, progress, false);
        }
        manager.updateAppWidget(id, views);
    }

    private static PendingIntent widgetAction(Context context, String action, int requestCode) {
        Intent intent = new Intent(context, EmuMusicWidgetProvider.class).setAction(action);
        return PendingIntent.getBroadcast(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    private static void sendMediaKey(Context context, int keyCode) {
        Intent mediaButtonIntent = new Intent(Intent.ACTION_MEDIA_BUTTON);
        mediaButtonIntent.setComponent(new ComponentName(
                context.getPackageName(),
                MediaButtonReceiver.class.getName()));
        mediaButtonIntent.putExtra(
                Intent.EXTRA_KEY_EVENT,
                new android.view.KeyEvent(android.view.KeyEvent.ACTION_DOWN, keyCode));
        context.sendBroadcast(mediaButtonIntent);
    }
}
