package com.emuplayer.app;

import android.Manifest;
import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.app.RecoverableSecurityException;
import android.content.ContentUris;
import android.content.ContentResolver;
import android.content.ClipData;
import android.content.ComponentName;
import android.content.ContentValues;
import android.content.Intent;
import android.content.IntentSender;
import android.content.pm.PackageManager;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.media.RingtoneManager;
import android.media.audiofx.Visualizer;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Looper;
import android.provider.MediaStore;
import android.provider.Settings;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;

import androidx.annotation.NonNull;
import androidx.media3.common.MediaItem;
import androidx.media3.common.MimeTypes;
import androidx.media3.transformer.Composition;
import androidx.media3.transformer.EditedMediaItem;
import androidx.media3.transformer.ExportException;
import androidx.media3.transformer.ExportResult;
import androidx.media3.transformer.Transformer;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.Collections;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.EventChannel;
import com.ryanheise.audioservice.AudioServiceActivity;

import java.util.HashMap;
import java.util.Map;

public class MainActivity extends AudioServiceActivity {
    private static final String RINGTONE_CHANNEL = "com.emuplayer.app/ringtone";
    private static final String MEDIA_ACTIONS_CHANNEL = "com.emuplayer.app/media_actions";
    private static final String INTEGRATION_CHANNEL = "com.emuplayer.app/android_integration";
    private static final String VISUALIZER_CHANNEL = "com.emuplayer.app/audio_visualizer";
    private static final String VISUALIZER_EVENTS_CHANNEL =
            "com.emuplayer.app/audio_visualizer_events";
    private static final String MUSIC_CLEANER_CHANNEL = "com.emuplayer.app/music_cleaner";
    private static final int STORAGE_PERMISSION_REQUEST = 702;
    private static final int MEDIA_ACTION_REQUEST = 703;
    private static final int NOTIFICATION_PERMISSION_REQUEST = 704;
    private static final int AUDIO_CAPTURE_PERMISSION_REQUEST = 705;
    private static final long TRIM_TIMEOUT_MS = 120_000L;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private final ExecutorService ringtoneExecutor = Executors.newSingleThreadExecutor();
    private final ExecutorService musicValidationExecutor = Executors.newSingleThreadExecutor();
    private MethodChannel.Result pendingMediaActionResult;
    private Uri pendingMediaActionUri;
    private String pendingMediaAction;
    private String pendingMediaActionTitle;
    private MethodChannel.Result pendingNotificationPermissionResult;
    private MethodChannel.Result pendingAudioCapturePermissionResult;
    private Visualizer visualizer;
    private EventChannel.EventSink visualizerEventSink;

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), RINGTONE_CHANNEL)
                .setMethodCallHandler(this::handleRingtoneCall);
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), MEDIA_ACTIONS_CHANNEL)
                .setMethodCallHandler(this::handleMediaActionCall);
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), INTEGRATION_CHANNEL)
                .setMethodCallHandler(this::handleIntegrationCall);
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), VISUALIZER_CHANNEL)
                .setMethodCallHandler(this::handleVisualizerCall);
        new EventChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), VISUALIZER_EVENTS_CHANNEL)
                .setStreamHandler(new EventChannel.StreamHandler() {
                    @Override
                    public void onListen(Object arguments, EventChannel.EventSink events) {
                        visualizerEventSink = events;
                    }

                    @Override
                    public void onCancel(Object arguments) {
                        visualizerEventSink = null;
                    }
                });
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), MUSIC_CLEANER_CHANNEL)
                .setMethodCallHandler(this::handleMusicCleanerCall);
    }

    private void handleVisualizerCall(
            @NonNull MethodCall call,
            @NonNull MethodChannel.Result result) {
        switch (call.method) {
            case "requestCapturePermission":
                requestAudioCapturePermission(result);
                break;
            case "startVisualizer":
                startVisualizer(call, result);
                break;
            case "setVisualizerPlaying":
                setVisualizerPlaying(call, result);
                break;
            case "stopVisualizer":
                releaseVisualizer();
                result.success(null);
                break;
            default:
                result.notImplemented();
        }
    }

    private boolean hasAudioCapturePermission() {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.M
                || checkSelfPermission(Manifest.permission.RECORD_AUDIO)
                == PackageManager.PERMISSION_GRANTED;
    }

    private void requestAudioCapturePermission(@NonNull MethodChannel.Result result) {
        if (hasAudioCapturePermission()) {
            result.success(true);
            return;
        }
        if (pendingAudioCapturePermissionResult != null) {
            result.error(
                    "PERMISSION_REQUEST_IN_PROGRESS",
                    "Audio capture permission is already being requested.",
                    null);
            return;
        }
        pendingAudioCapturePermissionResult = result;
        requestPermissions(
                new String[]{Manifest.permission.RECORD_AUDIO},
                AUDIO_CAPTURE_PERMISSION_REQUEST);
    }

    private void startVisualizer(
            @NonNull MethodCall call,
            @NonNull MethodChannel.Result result) {
        Number sessionId = call.argument("sessionId");
        if (sessionId == null || sessionId.intValue() <= 0) {
            result.error("INVALID_AUDIO_SESSION", "The player audio session is unavailable.", null);
            return;
        }
        if (!hasAudioCapturePermission()) {
            result.error("PERMISSION_DENIED", "Audio capture permission was not granted.", null);
            return;
        }

        releaseVisualizer();
        try {
            visualizer = new Visualizer(sessionId.intValue());
            int[] range = Visualizer.getCaptureSizeRange();
            int captureSize = range[1];
            int status = visualizer.setCaptureSize(captureSize);
            if (status != Visualizer.SUCCESS) {
                releaseVisualizer();
                result.error("VISUALIZER_INIT_FAILED", "Could not configure audio capture.", status);
                return;
            }
            visualizer.setDataCaptureListener(new Visualizer.OnDataCaptureListener() {
                @Override
                public void onWaveFormDataCapture(
                        Visualizer effect,
                        byte[] waveform,
                        int samplingRate) {
                    if (visualizerEventSink == null) return;
                    Map<String, Object> frame = new HashMap<>();
                    frame.put("waveform", waveform.clone());
                    visualizerEventSink.success(frame);
                }

                @Override
                public void onFftDataCapture(
                        Visualizer effect,
                        byte[] fft,
                        int samplingRate) {
                    if (visualizerEventSink == null) return;
                    Map<String, Object> frame = new HashMap<>();
                    frame.put("fft", fft.clone());
                    visualizerEventSink.success(frame);
                }
            }, captureRate(call), true, true);
            result.success(null);
        } catch (RuntimeException exception) {
            releaseVisualizer();
            result.error(
                    "VISUALIZER_INIT_FAILED",
                    exception.getMessage() == null
                            ? "This device cannot capture the active player audio session."
                            : exception.getMessage(),
                    null);
        }
    }

    private int captureRate(@NonNull MethodCall call) {
        int maxRate = Visualizer.getMaxCaptureRate();
        Boolean batterySaver = call.argument("batterySaver");
        return Boolean.TRUE.equals(batterySaver)
                ? Math.max(1000, maxRate / 2)
                : maxRate;
    }

    private void setVisualizerPlaying(
            @NonNull MethodCall call,
            @NonNull MethodChannel.Result result) {
        if (visualizer == null) {
            result.success(null);
            return;
        }
        Boolean playing = call.argument("playing");
        int status = visualizer.setEnabled(Boolean.TRUE.equals(playing));
        if (status != Visualizer.SUCCESS) {
            result.error("VISUALIZER_STATE_FAILED", "Could not update audio capture state.", status);
            return;
        }
        result.success(null);
    }

    private void releaseVisualizer() {
        if (visualizer == null) return;
        try {
            visualizer.setEnabled(false);
        } catch (RuntimeException ignored) {
            // Release still needs to run if the platform effect has already stopped.
        }
        visualizer.release();
        visualizer = null;
    }

    private void handleMusicCleanerCall(
            @NonNull MethodCall call,
            @NonNull MethodChannel.Result result) {
        if (!"validateAudio".equals(call.method)) {
            result.notImplemented();
            return;
        }
        final Uri uri;
        try {
            uri = mediaUri(call);
        } catch (Exception exception) {
            result.error("INVALID_MEDIA_URI", exception.getMessage(), null);
            return;
        }
        musicValidationExecutor.execute(() -> {
            String validation;
            MediaExtractor extractor = new MediaExtractor();
            try {
                extractor.setDataSource(this, uri, null);
                boolean hasAudioTrack = false;
                boolean hasAudioSample = false;
                for (int index = 0; index < extractor.getTrackCount(); index++) {
                    MediaFormat format = extractor.getTrackFormat(index);
                    String mime = format.getString(MediaFormat.KEY_MIME);
                    if (mime != null && mime.startsWith("audio/")) {
                        hasAudioTrack = true;
                        extractor.selectTrack(index);
                        if (extractor.readSampleData(
                                java.nio.ByteBuffer.allocate(65536),
                                0) >= 0) {
                            hasAudioSample = true;
                            break;
                        }
                        extractor.unselectTrack(index);
                    }
                }
                validation = !hasAudioTrack
                        ? "unsupported"
                        : hasAudioSample ? "valid" : "unreadable";
            } catch (IOException | RuntimeException exception) {
                validation = "unreadable";
            } finally {
                extractor.release();
            }
            String finalValidation = validation;
            mainHandler.post(() -> result.success(finalValidation));
        });
    }

    private void handleIntegrationCall(
            @NonNull MethodCall call,
            @NonNull MethodChannel.Result result) {
        switch (call.method) {
            case "notificationPermissionGranted":
                result.success(hasNotificationPermission());
                break;
            case "requestNotificationPermission":
                requestNotificationPermission(result);
                break;
            case "openNotificationSettings":
                openNotificationSettings(result);
                break;
            case "pinMusicWidget":
                pinMusicWidget(result);
                break;
            case "updateWidget":
                updateWidget(call, result);
                break;
            case "updateWidgetPlaying":
                updateWidgetPlaying(call, result);
                break;
            default:
                result.notImplemented();
        }
    }

    private boolean hasNotificationPermission() {
        return Build.VERSION.SDK_INT < 33
                || checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                == PackageManager.PERMISSION_GRANTED;
    }

    private void requestNotificationPermission(@NonNull MethodChannel.Result result) {
        if (hasNotificationPermission()) {
            result.success(true);
            return;
        }
        if (pendingNotificationPermissionResult != null) {
            result.error("PERMISSION_REQUEST_IN_PROGRESS", "Notification permission is already being requested.", null);
            return;
        }
        pendingNotificationPermissionResult = result;
        requestPermissions(
                new String[]{Manifest.permission.POST_NOTIFICATIONS},
                NOTIFICATION_PERMISSION_REQUEST);
    }

    private void openNotificationSettings(@NonNull MethodChannel.Result result) {
        try {
            Intent intent = new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS);
            intent.putExtra(Settings.EXTRA_APP_PACKAGE, getPackageName());
            startActivity(intent);
            result.success(null);
        } catch (Exception e) {
            result.error("NOTIFICATION_SETTINGS_FAILED", e.getMessage(), null);
        }
    }

    private void pinMusicWidget(@NonNull MethodChannel.Result result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            result.success(false);
            return;
        }
        try {
            AppWidgetManager manager = AppWidgetManager.getInstance(this);
            ComponentName provider = new ComponentName(this, EmuMusicWidgetProvider.class);
            result.success(manager.isRequestPinAppWidgetSupported()
                    && manager.requestPinAppWidget(provider, null, null));
        } catch (Exception e) {
            result.error("WIDGET_PIN_FAILED", e.getMessage(), null);
        }
    }

    private void updateWidget(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        String title = call.argument("title");
        String artist = call.argument("artist");
        Boolean playing = call.argument("playing");
        byte[] artwork = call.argument("artwork");
        android.content.SharedPreferences.Editor editor =
                getSharedPreferences(EmuMusicWidgetProvider.PREFERENCES, MODE_PRIVATE)
                .edit()
                .putString(EmuMusicWidgetProvider.KEY_TITLE, title == null ? "" : title)
                .putString(EmuMusicWidgetProvider.KEY_ARTIST, artist == null ? "" : artist)
                .putBoolean(EmuMusicWidgetProvider.KEY_PLAYING, Boolean.TRUE.equals(playing))
                .putLong(EmuMusicWidgetProvider.KEY_POSITION, 0)
                .putLong(EmuMusicWidgetProvider.KEY_DURATION, 0)
                .remove(EmuMusicWidgetProvider.KEY_ARTWORK);
        editor.apply();
        if (artwork != null && artwork.length > 0) {
            Bitmap bitmap = BitmapFactory.decodeByteArray(artwork, 0, artwork.length);
            if (bitmap != null) {
                EmuMusicWidgetProvider.setArtwork(this, bitmap);
            } else {
                android.util.Log.w("EmuPlayer", "Could not decode widget artwork bytes.");
            }
        }
        EmuMusicWidgetProvider.updateAll(this);
        result.success(null);
    }

    private void updateWidgetPlaying(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        Boolean playing = call.argument("playing");
        Number position = call.argument("positionMs");
        Number duration = call.argument("durationMs");
        getSharedPreferences(EmuMusicWidgetProvider.PREFERENCES, MODE_PRIVATE)
                .edit()
                .putBoolean(EmuMusicWidgetProvider.KEY_PLAYING, Boolean.TRUE.equals(playing))
                .putLong(EmuMusicWidgetProvider.KEY_POSITION,
                        position == null ? 0 : position.longValue())
                .putLong(EmuMusicWidgetProvider.KEY_DURATION,
                        duration == null ? 0 : duration.longValue())
                .apply();
        EmuMusicWidgetProvider.updateAll(this);
        result.success(null);
    }

    @Override
    public void onRequestPermissionsResult(
            int requestCode,
            @NonNull String[] permissions,
            @NonNull int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode == NOTIFICATION_PERMISSION_REQUEST
                && pendingNotificationPermissionResult != null) {
            MethodChannel.Result notificationResult = pendingNotificationPermissionResult;
            pendingNotificationPermissionResult = null;
            notificationResult.success(hasNotificationPermission());
        }
        if (requestCode == AUDIO_CAPTURE_PERMISSION_REQUEST
                && pendingAudioCapturePermissionResult != null) {
            MethodChannel.Result audioResult = pendingAudioCapturePermissionResult;
            pendingAudioCapturePermissionResult = null;
            audioResult.success(hasAudioCapturePermission());
        }
    }

    private void handleRingtoneCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        switch (call.method) {
            case "canWriteSettings":
                result.success(Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.System.canWrite(this));
                break;
            case "openWriteSettings":
                openWriteSettings(result);
                break;
            case "hasStoragePermission":
                result.success(hasStoragePermission());
                break;
            case "requestStoragePermission":
                requestStoragePermission(result);
                break;
            case "trimAudio":
                trimAudio(call, result);
                break;
            case "setRingtone":
                setRingtone(call, result);
                break;
            default:
                result.notImplemented();
        }
    }

    private void handleMediaActionCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        switch (call.method) {
            case "shareSong":
                shareSong(call, result);
                break;
            case "renameSong":
            case "deleteSong":
                beginMediaAction(call, result);
                break;
            default:
                result.notImplemented();
        }
    }

    private Uri mediaUri(@NonNull MethodCall call) {
        String uriValue = call.argument("uri");
        Uri uri;
        if (uriValue != null && !uriValue.isEmpty()) {
            uri = Uri.parse(uriValue);
        } else {
            Number id = call.argument("id");
            if (id == null) {
                throw new IllegalArgumentException("The selected audio file has no media identifier.");
            }
            uri = ContentUris.withAppendedId(
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                    id.longValue());
        }
        if (!"content".equals(uri.getScheme())) {
            throw new IllegalArgumentException("The selected audio file has an invalid media URI.");
        }
        return uri;
    }

    private void shareSong(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        try {
            Uri uri = mediaUri(call);
            String title = call.argument("title");
            Intent sendIntent = new Intent(Intent.ACTION_SEND);
            sendIntent.setType("audio/*");
            sendIntent.putExtra(Intent.EXTRA_STREAM, uri);
            sendIntent.putExtra(Intent.EXTRA_SUBJECT, title == null ? "" : title);
            sendIntent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            sendIntent.setClipData(ClipData.newRawUri(
                    title == null || title.trim().isEmpty() ? "Audio" : title,
                    uri));
            Intent chooser = Intent.createChooser(sendIntent, "Share song");
            chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            startActivity(chooser);
            result.success(null);
        } catch (Exception e) {
            String message = e.getMessage() == null ? e.toString() : e.getMessage();
            result.error("SHARE_FAILED", message, null);
        }
    }

    private void beginMediaAction(
            @NonNull MethodCall call,
            @NonNull MethodChannel.Result result) {
        if (pendingMediaActionResult != null) {
            result.error("MEDIA_ACTION_IN_PROGRESS", "Another song action is still in progress.", null);
            return;
        }

        final Uri uri;
        final String action = call.method;
        final String title = call.argument("title");
        try {
            uri = mediaUri(call);
            if ("renameSong".equals(action) && (title == null || title.trim().isEmpty())) {
                throw new IllegalArgumentException("Enter a song title.");
            }
        } catch (Exception e) {
            String message = e.getMessage() == null ? e.toString() : e.getMessage();
            result.error("INVALID_MEDIA_ACTION", message, null);
            return;
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                PendingIntent request = "deleteSong".equals(action)
                        ? MediaStore.createDeleteRequest(getContentResolver(), Collections.singletonList(uri))
                        : MediaStore.createWriteRequest(getContentResolver(), Collections.singletonList(uri));
                requestMediaApproval(uri, action, title, request.getIntentSender(), result);
            } catch (Exception e) {
                String message = e.getMessage() == null ? e.toString() : e.getMessage();
                result.error("MEDIA_PERMISSION_FAILED", message, null);
            }
            return;
        }

        try {
            executeMediaAction(uri, action, title);
            result.success(true);
        } catch (SecurityException e) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
                    && e instanceof RecoverableSecurityException) {
                RecoverableSecurityException recoverable = (RecoverableSecurityException) e;
                requestMediaApproval(
                        uri,
                        action,
                        title,
                        recoverable.getUserAction().getActionIntent().getIntentSender(),
                        result);
            } else {
                result.error("MEDIA_PERMISSION_DENIED", e.getMessage(), null);
            }
        } catch (Exception e) {
            String message = e.getMessage() == null ? e.toString() : e.getMessage();
            result.error("MEDIA_ACTION_FAILED", message, null);
        }
    }

    private void requestMediaApproval(
            Uri uri,
            String action,
            String title,
            IntentSender intentSender,
            MethodChannel.Result result) {
        pendingMediaActionUri = uri;
        pendingMediaAction = action;
        pendingMediaActionTitle = title;
        pendingMediaActionResult = result;
        try {
            startIntentSenderForResult(
                    intentSender,
                    MEDIA_ACTION_REQUEST,
                    null,
                    0,
                    0,
                    0);
        } catch (Exception e) {
            clearPendingMediaAction();
            String message = e.getMessage() == null ? e.toString() : e.getMessage();
            result.error("MEDIA_PERMISSION_FAILED", message, null);
        }
    }

    private void executeMediaAction(Uri uri, String action, String title) throws IOException {
        if (uri == null || action == null) {
            throw new IOException("The selected audio action is incomplete.");
        }
        ContentResolver resolver = getContentResolver();
        int affectedRows;
        if ("deleteSong".equals(action)) {
            affectedRows = resolver.delete(uri, null, null);
        } else if ("renameSong".equals(action)) {
            if (title == null || title.trim().isEmpty()) {
                throw new IOException("Enter a song title.");
            }
            ContentValues values = new ContentValues();
            String trimmedTitle = title.trim().replaceAll("[\\\\/:*?\"<>|]", "_");
            if (trimmedTitle.isEmpty()) {
                throw new IOException("Enter a valid song title.");
            }
            values.put(MediaStore.Audio.Media.TITLE, trimmedTitle);
            values.put(
                    MediaStore.MediaColumns.DISPLAY_NAME,
                    displayNameForTitle(resolver, uri, trimmedTitle));
            affectedRows = resolver.update(uri, values, null, null);
        } else {
            throw new IOException("Unsupported audio action.");
        }
        if (affectedRows == 0) {
            throw new IOException("Android could not find the selected audio file.");
        }
    }

    private String displayNameForTitle(
            ContentResolver resolver,
            Uri uri,
            String title) throws IOException {
        String currentName = null;
        try (android.database.Cursor cursor = resolver.query(
                uri,
                new String[]{MediaStore.MediaColumns.DISPLAY_NAME},
                null,
                null,
                null)) {
            if (cursor != null && cursor.moveToFirst()) {
                currentName = cursor.getString(0);
            }
        }
        if (currentName == null || currentName.isEmpty()) {
            throw new IOException("Android could not read the selected audio filename.");
        }

        int extensionIndex = currentName.lastIndexOf('.');
        String extension = extensionIndex > 0
                ? currentName.substring(extensionIndex)
                : "";
        String baseName = title;
        if (!extension.isEmpty()
                && baseName.toLowerCase(Locale.ROOT).endsWith(extension.toLowerCase(Locale.ROOT))) {
            baseName = baseName.substring(0, baseName.length() - extension.length());
        }
        return baseName + extension;
    }

    private void clearPendingMediaAction() {
        pendingMediaActionResult = null;
        pendingMediaActionUri = null;
        pendingMediaAction = null;
        pendingMediaActionTitle = null;
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != MEDIA_ACTION_REQUEST || pendingMediaActionResult == null) {
            return;
        }

        MethodChannel.Result result = pendingMediaActionResult;
        Uri uri = pendingMediaActionUri;
        String action = pendingMediaAction;
        String title = pendingMediaActionTitle;
        clearPendingMediaAction();

        if (resultCode != RESULT_OK) {
            result.success(false);
            return;
        }
        if ("deleteSong".equals(action)) {
            result.success(true);
            return;
        }
        try {
            executeMediaAction(uri, action, title);
            result.success(true);
        } catch (Exception e) {
            String message = e.getMessage() == null ? e.toString() : e.getMessage();
            result.error("MEDIA_ACTION_FAILED", message, null);
        }
    }

    private boolean hasStoragePermission() {
        return Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
                || Build.VERSION.SDK_INT < Build.VERSION_CODES.M
                || checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED;
    }

    private void requestStoragePermission(@NonNull MethodChannel.Result result) {
        if (hasStoragePermission()) {
            result.success(true);
            return;
        }
        requestPermissions(
                new String[]{Manifest.permission.WRITE_EXTERNAL_STORAGE},
                STORAGE_PERMISSION_REQUEST);
        result.success(false);
    }

    private void openWriteSettings(@NonNull MethodChannel.Result result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.System.canWrite(this)) {
            Intent intent = new Intent(
                    Settings.ACTION_MANAGE_WRITE_SETTINGS,
                    Uri.parse("package:" + getPackageName()));
            startActivity(intent);
        }
        result.success(null);
    }

    private void trimAudio(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        String inputPath = call.argument("inputPath");
        Number startValue = call.argument("startMs");
        Number endValue = call.argument("endMs");
        if (inputPath == null || startValue == null || endValue == null
                || startValue.longValue() < 0 || endValue.longValue() <= startValue.longValue()) {
            result.error("INVALID_RANGE", "Choose a valid audio segment.", null);
            return;
        }

        File inputFile = new File(inputPath);
        if (!inputFile.isFile()) {
            result.error("INPUT_NOT_FOUND", "The selected audio file could not be found.", null);
            return;
        }

        File outputFile = new File(getCacheDir(), "emu_ringtone_" + System.currentTimeMillis() + ".m4a");
        MediaItem mediaItem = new MediaItem.Builder()
                .setUri(Uri.fromFile(inputFile))
                .setClippingConfiguration(
                        new MediaItem.ClippingConfiguration.Builder()
                                .setStartPositionMs(startValue.longValue())
                                .setEndPositionMs(endValue.longValue())
                                .build())
                .build();
        EditedMediaItem editedMediaItem = new EditedMediaItem.Builder(mediaItem)
                .setRemoveVideo(true)
                .build();

        HandlerThread transformerThread = new HandlerThread("ringtone-transformer");
        transformerThread.start();
        Handler transformerHandler = new Handler(transformerThread.getLooper());
        AtomicBoolean completed = new AtomicBoolean(false);
        AtomicReference<Transformer> activeTransformer = new AtomicReference<>();
        Runnable[] timeoutTask = new Runnable[1];
        timeoutTask[0] = () -> {
            if (!completed.compareAndSet(false, true)) return;
            outputFile.delete();
            transformerHandler.post(() -> {
                Transformer transformer = activeTransformer.get();
                if (transformer != null) transformer.cancel();
                transformerThread.quitSafely();
            });
            result.error("TRIM_TIMEOUT", "Audio trimming took too long. Try a shorter segment.", null);
        };
        mainHandler.postDelayed(timeoutTask[0], TRIM_TIMEOUT_MS);

        boolean started = transformerHandler.post(() -> {
            try {
                Transformer transformer = new Transformer.Builder(getApplicationContext())
                    .setLooper(transformerThread.getLooper())
                    .setAudioMimeType(MimeTypes.AUDIO_AAC)
                    .addListener(new Transformer.Listener() {
                        @Override
                        public void onCompleted(
                                @NonNull Composition composition,
                                @NonNull ExportResult exportResult) {
                            finishTrim(
                                    result,
                                    completed,
                                    timeoutTask[0],
                                    transformerThread,
                                    outputFile,
                                    null,
                                    null);
                        }

                        @Override
                        public void onError(
                                @NonNull Composition composition,
                                @NonNull ExportResult exportResult,
                                @NonNull ExportException exportException) {
                            finishTrim(
                                    result,
                                    completed,
                                    timeoutTask[0],
                                    transformerThread,
                                    outputFile,
                                    "TRIM_FAILED",
                                    exportException.getMessage());
                        }
                    })
                    .build();
                activeTransformer.set(transformer);
                transformer.start(editedMediaItem, outputFile.getAbsolutePath());
            } catch (Exception e) {
                String message = e.getMessage() == null ? e.toString() : e.getMessage();
                finishTrim(
                        result,
                        completed,
                        timeoutTask[0],
                        transformerThread,
                        outputFile,
                        "TRIM_FAILED",
                        message);
            }
        });
        if (!started) {
            finishTrim(
                    result,
                    completed,
                    timeoutTask[0],
                    transformerThread,
                    outputFile,
                    "TRIM_FAILED",
                    "Could not start the audio trimming worker.");
        }
    }

    private void finishTrim(
            @NonNull MethodChannel.Result result,
            @NonNull AtomicBoolean completed,
            @NonNull Runnable timeoutTask,
            @NonNull HandlerThread transformerThread,
            @NonNull File outputFile,
            String errorCode,
            String errorMessage) {
        if (!completed.compareAndSet(false, true)) return;
        mainHandler.removeCallbacks(timeoutTask);
        if (errorCode == null) {
            mainHandler.post(() -> result.success(outputFile.getAbsolutePath()));
        } else {
            outputFile.delete();
            mainHandler.post(() -> result.error(errorCode, errorMessage, null));
        }
        transformerThread.quitSafely();
    }

    private void setRingtone(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.System.canWrite(this)) {
            result.error("WRITE_SETTINGS_DENIED", "Allow Emu Player to modify system settings first.", null);
            return;
        }
        if (!hasStoragePermission()) {
            result.error("STORAGE_PERMISSION_DENIED", "Storage permission is required to set the ringtone.", null);
            return;
        }

        String inputPath = call.argument("path");
        String title = call.argument("title");
        if (inputPath == null || title == null) {
            result.error("INVALID_ARGUMENTS", "Ringtone file and title are required.", null);
            return;
        }

        File source = new File(inputPath);
        if (!source.isFile()) {
            result.error("INPUT_NOT_FOUND", "The trimmed ringtone file could not be found.", null);
            return;
        }

        ringtoneExecutor.execute(() -> {
            Uri ringtoneUri = null;
            File legacyFile = null;
            try {
                String safeTitle = title.replaceAll("[^A-Za-z0-9._-]", "_");
                String fileName = "Emu_" + safeTitle + "_" + System.currentTimeMillis() + ".m4a";
                ContentResolver resolver = getContentResolver();
                ContentValues values = new ContentValues();
                values.put(MediaStore.Audio.Media.TITLE, title);
                values.put(MediaStore.Audio.Media.DISPLAY_NAME, fileName);
                values.put(MediaStore.Audio.Media.MIME_TYPE, "audio/mp4");
                values.put(MediaStore.Audio.Media.IS_RINGTONE, 1);
                values.put(MediaStore.Audio.Media.IS_MUSIC, 0);

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    values.put(
                            MediaStore.MediaColumns.RELATIVE_PATH,
                            Environment.DIRECTORY_RINGTONES + "/Emu Player");
                    values.put(MediaStore.MediaColumns.IS_PENDING, 1);
                    ringtoneUri = resolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values);
                    if (ringtoneUri == null) {
                        throw new IOException("Android could not create the ringtone entry.");
                    }
                    try (InputStream input = new FileInputStream(source);
                         OutputStream output = resolver.openOutputStream(ringtoneUri, "w")) {
                        if (output == null) {
                            throw new IOException("Android could not open the ringtone destination.");
                        }
                        copy(input, output);
                    }
                    ContentValues published = new ContentValues();
                    published.put(MediaStore.MediaColumns.IS_PENDING, 0);
                    resolver.update(ringtoneUri, published, null, null);
                } else {
                    File ringtoneDirectory = new File(
                            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_RINGTONES),
                            "Emu Player");
                    if (!ringtoneDirectory.exists() && !ringtoneDirectory.mkdirs()) {
                        throw new IOException("Could not create the Ringtones folder.");
                    }
                    legacyFile = new File(ringtoneDirectory, fileName);
                    try (InputStream input = new FileInputStream(source);
                         OutputStream output = new FileOutputStream(legacyFile)) {
                        copy(input, output);
                    }
                    values.put(MediaStore.Audio.Media.DATA, legacyFile.getAbsolutePath());
                    ringtoneUri = resolver.insert(
                            MediaStore.Audio.Media.getContentUriForPath(legacyFile.getAbsolutePath()),
                            values);
                    if (ringtoneUri == null) {
                        throw new IOException("Android could not register the ringtone.");
                    }
                }

                RingtoneManager.setActualDefaultRingtoneUri(
                        getApplicationContext(), RingtoneManager.TYPE_RINGTONE, ringtoneUri);
                mainHandler.post(() -> result.success(null));
            } catch (Exception e) {
                if (ringtoneUri != null) {
                    getContentResolver().delete(ringtoneUri, null, null);
                }
                if (legacyFile != null) {
                    legacyFile.delete();
                }
                String message = e.getMessage() == null ? e.toString() : e.getMessage();
                mainHandler.post(() -> result.error("SET_RINGTONE_FAILED", message, null));
            }
        });
    }

    private static void copy(@NonNull InputStream input, @NonNull OutputStream output) throws IOException {
        byte[] buffer = new byte[8192];
        int read;
        while ((read = input.read(buffer)) != -1) {
            output.write(buffer, 0, read);
        }
        output.flush();
    }

    @Override
    protected void onDestroy() {
        releaseVisualizer();
        musicValidationExecutor.shutdownNow();
        super.onDestroy();
    }
}
