import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

class AudioPlaybackService {
  AudioPlaybackService._();

  static final AudioPlaybackService instance = AudioPlaybackService._();

  EmuAudioHandler? _handler;
  Future<void>? _initialization;

  EmuAudioHandler get handler =>
      _handler ??
      (throw StateError(
        'AudioPlaybackService.initialize() must complete before playback use.',
      ));

  bool get isPlaybackActive => _handler?.isPlaybackActive ?? false;

  Future<void> initialize() {
    if (_handler != null) return Future<void>.value();
    final existing = _initialization;
    if (existing != null) return existing;

    final initialization = _initialize();
    _initialization = initialization;
    return initialization.whenComplete(() {
      if (_handler == null) _initialization = null;
    });
  }

  Future<void> _initialize() async {
    _handler = await AudioService.init<EmuAudioHandler>(
      builder: EmuAudioHandler.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.emuplayer.app.channel.audio',
        androidNotificationChannelName: 'Emu Player playback',
        androidNotificationChannelDescription: 'Music playback controls',
        notificationColor: Color.fromARGB(255, 3, 93, 218),
        androidNotificationIcon: 'mipmap/ic_launcher',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
        androidShowNotificationBadge: false,
        artDownscaleWidth: 512,
        artDownscaleHeight: 512,
        preloadArtwork: true,
        androidBrowsableRootExtras: <String, dynamic>{
          AndroidContentStyle.supportedKey: true,
          AndroidContentStyle.browsableHintKey:
              AndroidContentStyle.listItemHintValue,
          AndroidContentStyle.playableHintKey:
              AndroidContentStyle.listItemHintValue,
        },
      ),
    );
  }
}

class EmuAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  static const _fadeDuration = Duration(milliseconds: 300);
  static const _fadeSteps = 12;

  EmuAudioHandler() {
    _player.playbackEventStream.listen(
      _broadcastState,
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Audio service playback event failed: $error');
      },
    );
    _player.currentIndexStream.listen(_broadcastCurrentItem);
    _player.durationStream.listen((_) {
      _broadcastCurrentItem(_player.currentIndex);
    });
    _player.playerStateStream.listen((_) {
      _broadcastState(_player.playbackEvent);
    });
    unawaited(_configureAudioSession());
  }

  final AudioPlayer _player = AudioPlayer();
  final Map<String, MediaItem> _itemsById = <String, MediaItem>{};
  List<MediaItem> _library = <MediaItem>[];
  Map<String, List<MediaItem>> _browseItems = <String, List<MediaItem>>{};
  int _volumeTransition = 0;
  double _resumeVolume = 1;
  bool _fadingOut = false;
  bool _fadingIn = false;

  AudioPlayer get player => _player;

  bool get isPlaybackActive =>
      _player.playing ||
      _player.processingState == ProcessingState.loading ||
      _player.processingState == ProcessingState.buffering;

  Future<void> _configureAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      session.becomingNoisyEventStream.listen((_) {
        unawaited(pause());
      });
    } catch (error) {
      debugPrint('Audio session configuration failed: $error');
    }
  }

  Future<void> setQueue(
    AudioSource source,
    List<MediaItem> items, {
    int initialIndex = 0,
    bool preload = false,
  }) async {
    queue.add(List<MediaItem>.unmodifiable(items));
    await _player.setAudioSource(
      source,
      initialIndex: initialIndex,
      preload: preload,
    );
    _broadcastCurrentItem(_player.currentIndex);
    _broadcastState(_player.playbackEvent);
  }

  void updateLibrary({
    required List<MediaItem> songs,
    Map<String, List<MediaItem>> playlists = const <String, List<MediaItem>>{},
    Map<String, String> playlistTitles = const <String, String>{},
  }) {
    _library = List<MediaItem>.unmodifiable(songs);
    _itemsById
      ..clear()
      ..addEntries(_library.map((item) => MapEntry(item.id, item)));

    final artists = <String, List<MediaItem>>{};
    final albums = <String, List<MediaItem>>{};
    for (final item in _library) {
      artists.putIfAbsent(item.artist ?? 'Unknown artist', () => []).add(item);
      albums.putIfAbsent(item.album ?? 'Unknown album', () => []).add(item);
    }

    final children = <String, List<MediaItem>>{
      AudioService.browsableRootId: <MediaItem>[
        _folder('songs', 'Songs'),
        _folder('artists', 'Artists'),
        _folder('albums', 'Albums'),
        _folder('playlists', 'Playlists'),
      ],
      'songs': _library,
      'artists': artists.keys
          .map((artist) =>
              _folder('artist:${Uri.encodeComponent(artist)}', artist))
          .toList(),
      'albums': albums.keys
          .map((album) => _folder('album:${Uri.encodeComponent(album)}', album))
          .toList(),
      'playlists': playlists.entries
          .map(
            (entry) => _folder(
              'playlist:${entry.key}',
              playlistTitles[entry.key] ?? 'Playlist',
            ),
          )
          .toList(),
    };

    for (final entry in artists.entries) {
      children['artist:${Uri.encodeComponent(entry.key)}'] = entry.value;
    }
    for (final entry in albums.entries) {
      children['album:${Uri.encodeComponent(entry.key)}'] = entry.value;
    }
    for (final entry in playlists.entries) {
      final id = 'playlist:${entry.key}';
      final items = List<MediaItem>.unmodifiable(entry.value);
      children[id] = items;
      _itemsById.addEntries(items.map((item) => MapEntry(item.id, item)));
    }
    _browseItems = children;
  }

  MediaItem _folder(String id, String title) =>
      MediaItem(id: id, title: title, playable: false);

  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async =>
      _browseItems[parentMediaId] ?? const <MediaItem>[];

  @override
  Future<MediaItem?> getMediaItem(String mediaId) async => _itemsById[mediaId];

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    final requestedItem = _itemsById[mediaId];
    if (requestedItem == null || requestedItem.playable == false) return;

    final index = _library.indexWhere((item) => item.id == mediaId);
    if (index >= 0 && queue.value.length == _library.length) {
      await _player.seek(Duration.zero, index: index);
    } else {
      await _playLibraryItem(requestedItem);
    }
    await play();
  }

  Future<void> _playLibraryItem(MediaItem item) async {
    final index = _library.indexWhere((entry) => entry.id == item.id);
    final items = index >= 0 ? _library : <MediaItem>[item];
    final sources = items.map(_sourceFor).toList(growable: false);
    await setQueue(
      ConcatenatingAudioSource(children: sources),
      items,
      initialIndex: index >= 0 ? index : 0,
    );
  }

  AudioSource _sourceFor(MediaItem item) {
    final uri = Uri.tryParse(item.extras?['uri']?.toString() ?? '');
    final sourceUri = uri != null && uri.hasScheme ? uri : Uri.file(item.id);
    return AudioSource.uri(sourceUri, tag: item);
  }

  @override
  Future<void> play() async {
    if (!_fadingOut && !_fadingIn && _player.volume > 0) {
      _resumeVolume = _player.volume;
    }
    _fadingOut = false;
    _fadingIn = true;
    final transition = ++_volumeTransition;
    // just_audio's play future remains pending for the duration of playback.
    unawaited(
      _player.play().catchError((Object error, StackTrace stackTrace) {
        debugPrint('Audio service play failed: $error');
      }),
    );
    await _fadeIn(transition);
  }

  Future<void> _fadeIn(int transition) async {
    try {
      await _fadeVolumeTo(_resumeVolume, transition);
    } finally {
      if (transition == _volumeTransition) _fadingIn = false;
    }
  }

  @override
  Future<void> pause() async {
    if (!_fadingOut && !_fadingIn && _player.volume > 0) {
      _resumeVolume = _player.volume;
    }
    _fadingIn = false;
    _fadingOut = true;
    final transition = ++_volumeTransition;
    await _fadeVolumeTo(0, transition);
    if (transition != _volumeTransition) return;
    await _player.pause();
    _fadingOut = false;
  }

  @override
  Future<void> stop() async {
    _volumeTransition++;
    _fadingOut = false;
    _fadingIn = false;
    await _player.setVolume(_resumeVolume);
    await _player.stop();
    mediaItem.add(null);
    await super.stop();
  }

  Future<void> _fadeVolumeTo(double target, int transition) async {
    final start = _player.volume;
    if ((target - start).abs() < 0.001) return;

    final stepDuration = Duration(
      milliseconds: _fadeDuration.inMilliseconds ~/ _fadeSteps,
    );
    for (var step = 1; step <= _fadeSteps; step++) {
      await Future<void>.delayed(stepDuration);
      if (transition != _volumeTransition) return;
      final volume = start + (target - start) * step / _fadeSteps;
      await _player.setVolume(volume.clamp(0.0, 1.0).toDouble());
    }
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() async {
    if (_player.hasNext) await _player.seekToNext();
  }

  @override
  Future<void> skipToPrevious() async {
    if (_player.hasPrevious) {
      await _player.seekToPrevious();
    } else {
      await _player.seek(Duration.zero);
    }
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    final sequence = _player.sequence;
    if (sequence == null || index < 0 || index >= sequence.length) return;
    final shuffleIndices = _player.shuffleIndices;
    final actualIndex = _player.shuffleModeEnabled &&
            shuffleIndices != null &&
            index < shuffleIndices.length
        ? shuffleIndices[index]
        : index;
    await _player.seek(Duration.zero, index: actualIndex);
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    await _player.setLoopMode(switch (repeatMode) {
      AudioServiceRepeatMode.one => LoopMode.one,
      AudioServiceRepeatMode.all => LoopMode.all,
      _ => LoopMode.off,
    });
    _broadcastState(_player.playbackEvent);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    await _player.setShuffleModeEnabled(
      shuffleMode == AudioServiceShuffleMode.all,
    );
    _broadcastState(_player.playbackEvent);
  }

  @override
  Future<List<MediaItem>> search(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return const <MediaItem>[];
    return _library
        .where(
          (item) => '${item.title} ${item.artist ?? ''} ${item.album ?? ''}'
              .toLowerCase()
              .contains(normalized),
        )
        .toList(growable: false);
  }

  void _broadcastCurrentItem(int? index) {
    final sequence = _player.sequence;
    if (sequence == null ||
        index == null ||
        index < 0 ||
        index >= sequence.length) {
      return;
    }
    final tag = sequence[index].tag;
    if (tag is MediaItem) {
      mediaItem.add(tag.copyWith(duration: _player.duration));
    }
  }

  void _broadcastState(PlaybackEvent event) {
    final index = event.currentIndex;
    int? queueIndex = index;
    if (_player.shuffleModeEnabled && index != null) {
      final effectiveIndices = _player.effectiveIndices;
      if (effectiveIndices != null && index < effectiveIndices.length) {
        final inverseIndices = List<int>.filled(effectiveIndices.length, 0);
        for (var i = 0; i < effectiveIndices.length; i++) {
          inverseIndices[effectiveIndices[i]] = i;
        }
        queueIndex = inverseIndices[index];
      }
    }
    playbackState.add(
      PlaybackState(
        controls: <MediaControl>[
          MediaControl.skipToPrevious,
          _player.playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const <MediaAction>{
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const <int>[0, 1, 2],
        processingState: switch (_player.processingState) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: _player.playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: queueIndex,
        repeatMode: switch (_player.loopMode) {
          LoopMode.one => AudioServiceRepeatMode.one,
          LoopMode.all => AudioServiceRepeatMode.all,
          LoopMode.off => AudioServiceRepeatMode.none,
        },
        shuffleMode: _player.shuffleModeEnabled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
      ),
    );
  }

  @override
  Future<void> onTaskRemoved() async {
    if (!_player.playing) await stop();
  }
}
