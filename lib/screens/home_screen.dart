import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:just_audio/just_audio.dart';
import 'package:on_audio_query/on_audio_query.dart';

import '../app_config.dart';
import 'equalizer_screen.dart';
import 'full_player_screen.dart';

import '../app_theme.dart';
import '../services/audio_playback_service.dart';
import '../services/interstitial_ad_service.dart';
import '../services/music_library_service.dart';
import '../services/library_service.dart';
import '../services/media_actions_service.dart';
import '../services/android_integration_service.dart';
import 'audio_visualizer_screen.dart';
import 'music_cleaner_screen.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';
import 'playlist_screen.dart';
import 'ringtone_trim_screen.dart';
import 'youtube_screen.dart';
import '../widgets/responsive_layout.dart';
import '../widgets/emu_brand_title.dart';
import '../widgets/liquid_glass_info_card.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Future<void> _openEqualizer() async {
    if (!mounted) return;
    if (!Platform.isAndroid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Equalizer is available on Android only.'),
        ),
      );
      return;
    }
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const EqualizerScreen()),
    );
  }

  Future<void> _openRingtoneTrimmer(_Song song) async {
    if (!mounted) return;
    if (!Platform.isAndroid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ringtone setup is available on Android only.'),
        ),
      );
      return;
    }

    final resumePlayback = audioPlayer.playing;
    final resumeIndex = audioPlayer.currentIndex;
    final resumePosition = audioPlayer.position;
    if (resumeIndex != null) await audioPlayer.stop();
    if (!mounted) return;
    try {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => RingtoneTrimScreen(
            path: song.path,
            title: song.title,
            artist: song.artist,
            duration: song.duration,
          ),
        ),
      );
    } finally {
      if (mounted && resumeIndex != null) {
        try {
          await audioPlayer.seek(resumePosition, index: resumeIndex);
          if (resumePlayback) {
            unawaited(AudioPlaybackService.instance.handler.play());
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Could not restore playback: $e')),
            );
          }
        }
      }
    }
  }

  int tab = 0;
  int bottomTab = 0;
  int selectedSong = -1;
  _Song? _albumFilter;

  bool playing = false;
  bool reverse = false;
  bool scanning = true;
  bool shuffleEnabled = false;
  bool libraryReady = false;
  bool _queueReady = false;

  Future<void>? _queueLoadFuture;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  StreamSubscription<int?>? _currentIndexSubscription;
  StreamSubscription<PlaybackEvent>? _playbackEventSubscription;
  StreamSubscription<PlaybackState>? _widgetStateSubscription;
  StreamSubscription<bool>? _notificationClickSubscription;
  Timer? _sleepTimer;
  DateTime? _sleepTimerEnd;
  Color? _dynamicArtworkColor;
  Color? _infoCardArtworkColor;
  Color? _infoCardArtworkSecondaryColor;
  int _artworkColorRequest = 0;
  final Map<int, Future<_ArtworkPalette?>> _artworkPaletteCache = {};
  bool? _lastWidgetPlaying;
  int _lastWidgetProgressUpdate = 0;
  bool _pendingNotificationOpen = false;
  bool _hasPlaybackSelection = false;
  bool _updatingQueue = false;

  LoopMode repeatMode = LoopMode.off;

  String? scanError;
  String query = '';

  final OnAudioQuery audioQuery = MusicLibraryService.instance.audioQuery;
  late final AudioPlayer audioPlayer =
      AudioPlaybackService.instance.handler.player;

  void _attachPlayerListeners() {
    _playerStateSubscription?.cancel();
    _currentIndexSubscription?.cancel();
    _playbackEventSubscription?.cancel();

    _playerStateSubscription = audioPlayer.playerStateStream.listen((state) {
      if (!mounted) return;
      if (playing != state.playing) {
        setState(() => playing = state.playing);
      }
      if (state.playing && !_updatingQueue) {
        final index = audioPlayer.currentIndex;
        if (index != null) _selectSong(index);
      }
    });

    _currentIndexSubscription = audioPlayer.currentIndexStream.listen((index) {
      if (index == null ||
          _updatingQueue ||
          (!_hasPlaybackSelection && !audioPlayer.playing)) {
        return;
      }
      _selectSong(index);
    });

    _widgetStateSubscription = AudioPlaybackService
        .instance.handler.playbackState
        .listen(_updateWidgetPlayback);

    _playbackEventSubscription = audioPlayer.playbackEventStream.listen(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Audio playback failed: $error');
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Playback error: $error')));
      },
    );
  }

  final TextEditingController search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  final List<_Song> songs = [];
  final List<LocalMusicFile> indexedSongs = [];

  Set<String> get favoritePaths {
    if (!libraryReady) return {};
    return LibraryService.instance.favorites;
  }

  Color _textColor(BuildContext context) =>
      Theme.of(context).colorScheme.onSurface;

  Color _mutedColor(BuildContext context) =>
      Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.58);

  Color _surfaceColor(BuildContext context) =>
      Theme.of(context).colorScheme.surface;

  @override
  void initState() {
    super.initState();

    _attachPlayerListeners();
    AppThemeController.instance.addListener(_onThemeChanged);
    _notificationClickSubscription =
        AudioService.notificationClicked.listen((clicked) {
      if (!clicked) return;
      if (selectedSong >= 0) {
        _openPlayer();
      } else {
        _pendingNotificationOpen = true;
      }
    });

    _initializeLibrary();
  }

  void _selectSong(int index) {
    if (!mounted || index < 0 || index >= songs.length) return;
    final song = songs[index];
    final selectionChanged = selectedSong != index;
    _hasPlaybackSelection = true;
    if (!selectionChanged) {
      _showPendingPlayer();
      return;
    }
    setState(() => selectedSong = index);
    if (LibraryService.instance.lastPlayedPath != song.path) {
      unawaited(LibraryService.instance.rememberLastPlayedPath(song.path));
    }
    unawaited(_updateDynamicArtworkColor(index));
    unawaited(_publishWidgetState(index));
    _showPendingPlayer();
  }

  void _onThemeChanged() {
    if (selectedSong >= 0) {
      unawaited(_updateDynamicArtworkColor(selectedSong));
    }
    if (mounted) setState(() {});
  }

  Future<void> _initializeLibrary() async {
    try {
      await LibraryService.instance.init();

      if (!mounted) return;
      setState(() => libraryReady = true);

      await _scanSongs();
    } catch (e) {
      if (mounted) {
        setState(() {
          scanning = false;
          scanError = 'Could not initialize music library: $e';
        });
      }
    }
  }

  Future<void> _scanSongs({String? removedPath}) async {
    if (!mounted) return;

    setState(() {
      scanning = true;
      scanError = null;
    });

    try {
      final allowed = await MusicLibraryService.instance.ensurePermission();

      if (!allowed) {
        if (!mounted) return;
        setState(() {
          scanning = false;
          scanError = 'Music access permission is required.';
        });
        return;
      }

      final result = await MusicLibraryService.instance.scanSongs();
      final currentPath = _currentSongPath();
      final wasPlaying = audioPlayer.playing;
      final position = audioPlayer.position;

      final found = result
          .where((item) => item.path.isNotEmpty && (item.durationMs ?? 0) > 0)
          .map(
            (item) => _Song(
              id: item.id,
              title: item.title,
              artist:
                  (item.artist == '<unknown>') ? 'Unknown artist' : item.artist,
              album: (item.album.isEmpty || item.album == '<unknown>')
                  ? 'Unknown album'
                  : item.album,
              icon: Icons.music_note,
              path: item.path,
              uri: item.uri,
              duration: Duration(milliseconds: item.durationMs ?? 0),
              albumId: item.albumId,
            ),
          )
          .toList();

      if (!mounted) return;

      final oldOrder = songs.map((song) => song.path).toList();
      final newOrder = found.map((song) => song.path).toList();
      final queueChanged = !_samePaths(oldOrder, newOrder);

      setState(() {
        songs
          ..clear()
          ..addAll(found);
        indexedSongs
          ..clear()
          ..addAll(result);
      });

      await _updateMediaBrowseCatalog(found);
      if (queueChanged || !_queueReady) {
        _queueReady = false;
        var preferredPath =
            currentPath ?? LibraryService.instance.lastPlayedPath;
        if (preferredPath == removedPath) preferredPath = null;
        _updatingQueue = true;
        try {
          await _loadBackgroundQueue(preferredPath: preferredPath);

          final restoredIndex = preferredPath == null
              ? -1
              : songs.indexWhere((song) => song.path == preferredPath);
          if (restoredIndex >= 0) {
            _hasPlaybackSelection = true;
            if (currentPath != null) {
              await audioPlayer.seek(position, index: restoredIndex);
              if (wasPlaying) {
                unawaited(AudioPlaybackService.instance.handler.play());
              }
            }
            _selectSong(restoredIndex);
          } else {
            _hasPlaybackSelection = false;
            if (mounted) setState(() => selectedSong = -1);
          }
        } finally {
          _updatingQueue = false;
        }
      } else if (currentPath != null) {
        final restoredIndex =
            songs.indexWhere((song) => song.path == currentPath);
        if (restoredIndex >= 0) _selectSong(restoredIndex);
      }

      if (!mounted) return;
      setState(() {
        scanning = false;
      });
      _showPendingPlayer();
    } catch (e) {
      _queueReady = false;
      if (!mounted) return;
      setState(() {
        scanning = false;
        scanError = 'Could not scan device music: $e';
      });
    }
  }

  @override
  void dispose() {
    _sleepTimer?.cancel();
    _playerStateSubscription?.cancel();
    _currentIndexSubscription?.cancel();
    _playbackEventSubscription?.cancel();
    _widgetStateSubscription?.cancel();
    _notificationClickSubscription?.cancel();
    AppThemeController.instance.removeListener(_onThemeChanged);
    _searchFocus.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> _loadBackgroundQueue({String? preferredPath}) {
    if (_queueReady) return Future<void>.value();
    if (songs.isEmpty) return Future<void>.value();

    final existing = _queueLoadFuture;
    if (existing != null) return existing;

    final snapshot = List<_Song>.from(songs);
    final initialIndex = preferredPath == null
        ? 0
        : snapshot.indexWhere((song) => song.path == preferredPath);
    final future = _buildBackgroundQueue(
      snapshot,
      initialIndex: initialIndex < 0 ? 0 : initialIndex,
    );
    _queueLoadFuture = future;

    return future.whenComplete(() {
      if (identical(_queueLoadFuture, future)) {
        _queueLoadFuture = null;
      }
    });
  }

  String? _currentSongPath() {
    final index = audioPlayer.currentIndex;
    final sequence = audioPlayer.sequence;
    if (index != null &&
        index >= 0 &&
        sequence != null &&
        index < sequence.length) {
      final tag = sequence[index].tag;
      if (tag is MediaItem) return tag.id;
    }
    if (selectedSong >= 0 && selectedSong < songs.length) {
      return songs[selectedSong].path;
    }
    return null;
  }

  bool _samePaths(List<String> first, List<String> second) {
    if (first.length != second.length) return false;
    for (var index = 0; index < first.length; index++) {
      if (first[index] != second[index]) return false;
    }
    return true;
  }

  Future<void> _buildBackgroundQueue(
    List<_Song> queueSongs, {
    required int initialIndex,
  }) async {
    try {
      final children = <AudioSource>[];
      final mediaItems = <MediaItem>[];

      for (final song in queueSongs) {
        final item = _mediaItemForSong(song);
        mediaItems.add(item);
        children.add(
          AudioSource.uri(
            song.uri != null &&
                    (song.uri!.startsWith('content://') ||
                        song.uri!.startsWith('file://'))
                ? Uri.parse(song.uri!)
                : Uri.file(song.path),
            tag: item,
          ),
        );
      }

      if (queueSongs.isEmpty) return;

      final queue = ConcatenatingAudioSource(children: children);

      await AudioPlaybackService.instance.handler.setQueue(
        queue,
        mediaItems,
        initialIndex: initialIndex,
        preload: false,
      );

      await audioPlayer.setLoopMode(repeatMode);
      await audioPlayer.setShuffleModeEnabled(shuffleEnabled);

      _queueReady = true;
    } catch (e) {
      _queueReady = false;
      debugPrint('Background queue error: $e');
      rethrow;
    }
  }

  MediaItem _mediaItemForSong(_Song song) => MediaItem(
        id: song.path,
        album: song.album,
        title: song.title,
        artist: song.artist,
        duration: song.duration,
        artUri: song.albumId == null
            ? null
            : Uri.parse(
                'content://media/external/audio/albumart/${song.albumId}',
              ),
        extras: <String, dynamic>{
          'uri': song.uri ?? '',
          'mediaStoreId': song.id,
        },
      );

  Future<void> _updateMediaBrowseCatalog(List<_Song> scannedSongs) async {
    final service = AudioPlaybackService.instance.handler;
    final mediaItems = scannedSongs.map(_mediaItemForSong).toList();
    service.updateLibrary(songs: mediaItems);

    if (!supabaseAvailable) return;

    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;

    try {
      final playlists = await Supabase.instance.client
          .from('playlists')
          .select('id,title')
          .eq('user_id', userId);
      final playlistIds =
          playlists.map((row) => row['id']).whereType<Object>().toList();
      if (playlistIds.isEmpty) return;

      final playlistSongs = await Supabase.instance.client
          .from('playlist_songs')
          .select('playlist_id,song_path')
          .inFilter('playlist_id', playlistIds);
      final songsByPath = <String, MediaItem>{
        for (final item in mediaItems) item.id: item,
      };
      final songsByPlaylist = <String, List<MediaItem>>{};
      for (final row in playlistSongs) {
        final path = row['song_path']?.toString();
        final item = path == null ? null : songsByPath[path];
        if (item != null) {
          songsByPlaylist
              .putIfAbsent(row['playlist_id'].toString(), () => [])
              .add(item);
        }
      }

      final playlistNames = <String, String>{
        for (final row in playlists)
          row['id'].toString(): row['title']?.toString() ?? 'Playlist',
      };
      service.updateLibrary(
        songs: mediaItems,
        playlists: <String, List<MediaItem>>{
          for (final row in playlists)
            row['id'].toString():
                songsByPlaylist[row['id'].toString()] ?? <MediaItem>[],
        },
        playlistTitles: playlistNames,
      );
    } catch (error, stackTrace) {
      debugPrint('Could not load playlists for media browsing: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> _updateDynamicArtworkColor(int index) async {
    final controller = AppThemeController.instance;
    final request = ++_artworkColorRequest;
    if (index < 0 || index >= songs.length) {
      if (mounted &&
          (_dynamicArtworkColor != null ||
              _infoCardArtworkColor != null ||
              _infoCardArtworkSecondaryColor != null)) {
        setState(() {
          _dynamicArtworkColor = null;
          _infoCardArtworkColor = null;
          _infoCardArtworkSecondaryColor = null;
        });
      }
      return;
    }

    final song = songs[index];
    if (song.albumId == null) {
      if (mounted && request == _artworkColorRequest) {
        setState(() {
          _dynamicArtworkColor = null;
          _infoCardArtworkColor = null;
          _infoCardArtworkSecondaryColor = null;
        });
      }
      return;
    }
    try {
      final palette = await _artworkPaletteCache.putIfAbsent(
        song.albumId!,
        () => _extractArtworkPalette(song.albumId!),
      );
      if (mounted && request == _artworkColorRequest) {
        setState(() {
          _infoCardArtworkColor = palette?.primary;
          _infoCardArtworkSecondaryColor = palette?.secondary;
          _dynamicArtworkColor =
              controller.dynamicAlbumColors ? palette?.primary : null;
        });
      }
    } catch (error) {
      debugPrint('Could not derive album-art colors: $error');
      if (mounted && request == _artworkColorRequest) {
        setState(() {
          _dynamicArtworkColor = null;
          _infoCardArtworkColor = null;
          _infoCardArtworkSecondaryColor = null;
        });
      }
    }
  }

  Future<_ArtworkPalette?> _extractArtworkPalette(int albumId) async {
    final bytes = await audioQuery.queryArtwork(
      albumId,
      ArtworkType.ALBUM,
      size: 48,
      quality: 70,
    );
    if (bytes == null || bytes.isEmpty) return null;

    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 32,
      targetHeight: 32,
    );
    try {
      final frame = await codec.getNextFrame();
      try {
        final data =
            await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (data == null) return null;

        final red = List<int>.filled(12, 0);
        final green = List<int>.filled(12, 0);
        final blue = List<int>.filled(12, 0);
        final counts = List<int>.filled(12, 0);
        var totalRed = 0;
        var totalGreen = 0;
        var totalBlue = 0;
        var totalSamples = 0;
        for (var y = 0; y < 32; y += 2) {
          for (var x = 0; x < 32; x += 2) {
            final offset = (y * 32 + x) * 4;
            final r = data.getUint8(offset);
            final g = data.getUint8(offset + 1);
            final b = data.getUint8(offset + 2);
            final hsl = HSLColor.fromColor(Color.fromARGB(255, r, g, b));
            if (hsl.saturation < 0.3 || hsl.lightness < 0.18) continue;
            final bin = (hsl.hue / 30).floor().clamp(0, 11).toInt();
            red[bin] += r;
            green[bin] += g;
            blue[bin] += b;
            counts[bin]++;
            totalRed += r;
            totalGreen += g;
            totalBlue += b;
            totalSamples++;
          }
        }

        var dominantBin = -1;
        var secondaryBin = -1;
        for (var bin = 0; bin < counts.length; bin++) {
          if (counts[bin] == 0) continue;
          if (dominantBin < 0 || counts[bin] > counts[dominantBin]) {
            secondaryBin = dominantBin;
            dominantBin = bin;
          } else if (secondaryBin < 0 || counts[bin] > counts[secondaryBin]) {
            secondaryBin = bin;
          }
        }
        if (totalSamples == 0 || dominantBin < 0) return null;

        Color averageFor(int bin) => Color.fromARGB(
              255,
              red[bin] ~/ counts[bin],
              green[bin] ~/ counts[bin],
              blue[bin] ~/ counts[bin],
            );

        Color enrich(Color color) {
          final hsl = HSLColor.fromColor(color);
          return hsl
              .withSaturation(math.max(hsl.saturation, .58))
              .withLightness(hsl.lightness.clamp(.48, .68).toDouble())
              .toColor();
        }

        final primary = enrich(
          Color.fromARGB(
            255,
            totalRed ~/ totalSamples,
            totalGreen ~/ totalSamples,
            totalBlue ~/ totalSamples,
          ),
        );
        final secondary = secondaryBin >= 0 && counts[secondaryBin] > 0
            ? enrich(averageFor(secondaryBin))
            : HSLColor.fromColor(primary)
                .withHue((HSLColor.fromColor(primary).hue + 42) % 360)
                .toColor();
        return _ArtworkPalette(primary, secondary);
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  Future<void> _publishWidgetState(int index) async {
    if (index < 0 || index >= songs.length) return;
    final song = songs[index];
    Uint8List? artwork;
    if (song.albumId != null) {
      try {
        artwork = await audioQuery.queryArtwork(
          song.albumId!,
          ArtworkType.ALBUM,
          size: 256,
          quality: 75,
        );
      } catch (error) {
        debugPrint('Could not load widget artwork: $error');
      }
    }
    await AndroidIntegrationService.instance.updateWidget(
      title: song.title,
      artist: song.artist,
      artwork: artwork,
      playing: audioPlayer.playing,
    );
  }

  void _updateWidgetPlayback(PlaybackState state) {
    final position = state.updatePosition;
    final shouldRefresh = _lastWidgetPlaying != state.playing ||
        (position.inSeconds - _lastWidgetProgressUpdate).abs() >= 5;
    if (!shouldRefresh) return;
    _lastWidgetPlaying = state.playing;
    _lastWidgetProgressUpdate = position.inSeconds;
    unawaited(
      AndroidIntegrationService.instance.updateWidgetPlayback(
        playing: state.playing,
        position: position,
        duration: audioPlayer.duration ?? Duration.zero,
      ),
    );
  }

  Future<void> playSong(int index) async {
    if (index < 0 || index >= songs.length) return;

    try {
      await _loadBackgroundQueue();

      if (!_queueReady || index >= songs.length) {
        throw StateError('Music queue is not ready.');
      }

      final song = songs[index];

      _hasPlaybackSelection = true;
      await audioPlayer.seek(Duration.zero, index: index);

      await LibraryService.instance.recordPlay(
        path: song.path,
        title: song.title,
        artist: song.artist,
      );
      await LibraryService.instance.rememberLastPlayedPath(song.path);

      _selectSong(index);
      // play() completes when the track ends. Don't keep the UI action pending
      // for the full duration of the song.
      unawaited(AudioPlaybackService.instance.handler.play());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to play this audio file: $e')),
        );
      }
    }
  }

  Future<void> togglePlayback() async {
    if (selectedSong < 0 && songs.isNotEmpty) {
      await playSong(0);
    } else if (audioPlayer.playing) {
      await AudioPlaybackService.instance.handler.pause();
    } else {
      unawaited(AudioPlaybackService.instance.handler.play());
    }
  }

  Future<void> nextSong() async {
    if (songs.isEmpty) return;

    final current = audioPlayer.currentIndex ?? selectedSong;

    if (current < songs.length - 1) {
      await audioPlayer.seekToNext();
    } else if (repeatMode == LoopMode.all) {
      await audioPlayer.seek(Duration.zero, index: 0);
    }
  }

  Future<void> previousSong() async {
    if (songs.isEmpty) return;

    final current = audioPlayer.currentIndex ?? selectedSong;

    if (current > 0) {
      await audioPlayer.seekToPrevious();
    } else {
      await audioPlayer.seek(Duration.zero, index: 0);
    }

    if (!audioPlayer.playing) {
      unawaited(AudioPlaybackService.instance.handler.play());
    }
  }

  Future<void> _toggleFavorite(_Song song) async {
    try {
      await LibraryService.instance.toggleFavorite(song.path);

      if (mounted) {
        setState(() {});

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              favoritePaths.contains(song.path)
                  ? 'Added to Favorites'
                  : 'Removed from Favorites',
            ),
            duration: const Duration(seconds: 1),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update favorite: $e')),
        );
      }
    }
  }

  Future<void> _toggleShuffle() async {
    shuffleEnabled = !shuffleEnabled;

    await audioPlayer.setShuffleModeEnabled(shuffleEnabled);

    if (mounted) setState(() {});
  }

  Future<void> _cycleRepeat() async {
    if (repeatMode == LoopMode.off) {
      repeatMode = LoopMode.one;
    } else if (repeatMode == LoopMode.one) {
      repeatMode = LoopMode.all;
    } else {
      repeatMode = LoopMode.off;
    }

    await audioPlayer.setLoopMode(repeatMode);

    if (mounted) setState(() {});
  }

  List<_Song> get _visibleSongs {
    List<_Song> result;

    if (tab == 0) {
      result = List<_Song>.from(songs);
    } else if (tab == 1) {
      result =
          songs.where((song) => favoritePaths.contains(song.path)).toList();
    } else if (tab == 2) {
      final history = libraryReady
          ? LibraryService.instance.recentlyPlayed
          : <Map<String, dynamic>>[];

      result = history
          .map((item) {
            final path = item['path']?.toString();

            for (final song in songs) {
              if (song.path == path) return song;
            }

            return null;
          })
          .whereType<_Song>()
          .toList();
    } else {
      final paths =
          libraryReady ? LibraryService.instance.mostPlayedPaths : <String>[];

      result = paths
          .map((path) {
            for (final song in songs) {
              if (song.path == path) return song;
            }

            return null;
          })
          .whereType<_Song>()
          .toList();
    }

    final albumFilter = _albumFilter;
    if (albumFilter != null) {
      result = result
          .where(
            (song) =>
                song.album.toLowerCase() == albumFilter.album.toLowerCase() &&
                song.artist.toLowerCase() == albumFilter.artist.toLowerCase(),
          )
          .toList();
    }

    final searchTerms = query.trim().toLowerCase().split(RegExp(r'\s+'));
    if (searchTerms.length == 1 && searchTerms.first.isEmpty) {
      searchTerms.clear();
    }
    if (searchTerms.isNotEmpty) {
      result = result
          .where((song) => searchTerms.every(song.searchIndex.contains))
          .toList();
    }

    if (reverse) {
      result = result.reversed.toList();
    }

    return result;
  }

  Future<void> _refreshSongs({String? removedPath}) async {
    await _scanSongs(removedPath: removedPath);
  }

  void _openAlbum(_Song song) {
    search.clear();
    setState(() {
      bottomTab = 0;
      tab = 0;
      query = '';
      _albumFilter = song;
    });
  }

  void _handleSearchChanged(String value) {
    final currentPath = (audioPlayer.currentIndex != null &&
            audioPlayer.currentIndex! >= 0 &&
            audioPlayer.currentIndex! < songs.length)
        ? songs[audioPlayer.currentIndex!].path
        : null;

    setState(() {
      query = value;
      if (currentPath != null && selectedSong < 0) {
        final rememberedIndex =
            songs.indexWhere((song) => song.path == currentPath);
        if (rememberedIndex >= 0) {
          selectedSong = rememberedIndex;
        }
      }
    });
  }

  void _openLibrarySearch() {
    setState(() {
      bottomTab = 1;
      tab = 0;
      _albumFilter = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _clearSearch() {
    if (search.text.isEmpty) {
      _searchFocus.unfocus();
      return;
    }

    search.clear();
    setState(() => query = '');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _searchFocus.unfocus();
    });
  }

  Future<void> _shareSong(_Song song) async {
    if (!Platform.isAndroid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sharing songs is available on Android.')),
      );
      return;
    }
    try {
      await MediaActionsService.instance.shareSong(
        id: song.id,
        uri: song.uri,
        title: song.title,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share song: $e')),
      );
    }
  }

  Future<void> _renameSong(_Song song) async {
    if (!Platform.isAndroid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Renaming songs is available on Android.')),
      );
      return;
    }

    final controller = TextEditingController(text: song.title);
    String? newTitle;
    try {
      newTitle = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Rename Song'),
          content: TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Song title'),
            onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('Rename'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open rename dialog: $error')),
      );
      return;
    } finally {
      controller.dispose();
    }

    final trimmedTitle = newTitle?.trim();
    if (trimmedTitle == null || trimmedTitle.isEmpty || !mounted) return;
    if (trimmedTitle == song.title) return;

    try {
      final renamed = await MediaActionsService.instance.renameSong(
        id: song.id,
        uri: song.uri,
        title: trimmedTitle,
      );
      if (!mounted) return;
      if (!renamed) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Rename was canceled.')),
        );
        return;
      }
      await _refreshSongs();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Song renamed.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not rename song: $e')),
      );
    }
  }

  Future<void> _deleteSong(_Song song) async {
    if (!Platform.isAndroid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Deleting songs is available on Android.')),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Song?'),
        content: Text('Delete "${song.title}" from this device?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final deleted = await MediaActionsService.instance.deleteSong(
        id: song.id,
        uri: song.uri,
      );
      if (!mounted) return;
      if (!deleted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Delete was canceled.')),
        );
        return;
      }
      await LibraryService.instance.forgetSong(song.path);
      await _refreshSongs(removedPath: song.path);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Song deleted.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete song: $e')),
      );
    }
  }

  List<Map<String, String>> get _playlistSongData => songs
      .map(
        (song) => <String, String>{
          'path': song.path,
          'title': song.title,
          'artist': song.artist,
        },
      )
      .toList(growable: false);

  Future<void> _playPlaylistSong(String path) async {
    final index = songs.indexWhere((song) => song.path == path);

    if (index >= 0) {
      await playSong(index);
    }
  }

  void _openWatch() {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (watchContext) => Scaffold(
          body: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
                child: Row(children: [
                  IconButton(
                      onPressed: () => Navigator.pop(watchContext),
                      icon: const Icon(Icons.arrow_back_rounded)),
                  const Text('Watch & Play',
                      style:
                          TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
                ]),
              ),
              const Expanded(child: YoutubeSearchScreen()),
            ]),
          ),
        ),
      ),
    );
  }

  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    );
  }

  void _openMusicTool(String tool) {
    switch (tool) {
      case 'visualizer':
        if (!AppThemeController.instance.visualizerEnabled) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Enable the visualizer in Settings.')),
          );
          return;
        }
        if (selectedSong < 0 || selectedSong >= songs.length) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Play a song to open the visualizer.')),
          );
          return;
        }
        _openVisualizer(songs[selectedSong]);
        break;
      case 'cleaner':
        if (!Platform.isAndroid) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Music Cleaner is available on Android.')),
          );
          return;
        }
        Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => MusicCleanerScreen(
              initialFiles: List<LocalMusicFile>.unmodifiable(indexedSongs),
              onLibraryChanged: _refreshSongs,
            ),
          ),
        );
        break;
    }
  }

  void _openVisualizer(_Song initialSong) {
    if (!Platform.isAndroid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Live audio visualization is available on Android.'),
        ),
      );
      return;
    }
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => AudioVisualizerScreen(
          player: audioPlayer,
          initialIndex: songs.indexOf(initialSong),
          accent: _dynamicArtworkColor,
          tracks: songs
              .map(
                (song) => VisualizerTrack(
                  title: song.title,
                  artist: song.artist,
                  artwork: song.albumId == null
                      ? null
                      : () => audioQuery.queryArtwork(
                            song.albumId!,
                            ArtworkType.ALBUM,
                            size: 512,
                            quality: 80,
                          ),
                ),
              )
              .toList(growable: false),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _visibleSongs;
    final textColor = _textColor(context);
    final mutedColor = _mutedColor(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = Theme.of(context).colorScheme.primary;
    final secondary = Theme.of(context).colorScheme.secondary;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              children: [
                if (bottomTab == 0) ...[
                  Expanded(child: _homeDashboard()),
                ] else if (bottomTab == 1 || bottomTab == 2) ...[
                  Padding(
                    padding: responsivePagePadding(
                      context,
                      left: 20,
                      top: 14,
                      right: 12,
                      bottom: 12,
                    ),
                    child: Row(
                      children: [
                        const Expanded(child: EmuBrandTitle(iconSize: 45)),
                        PopupMenuButton<String>(
                          tooltip: 'Music tools',
                          onSelected: _openMusicTool,
                          itemBuilder: (context) => const [
                            PopupMenuItem(
                              value: 'visualizer',
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.graphic_eq),
                                title: Text('Live visualizer'),
                              ),
                            ),
                            PopupMenuItem(
                              value: 'cleaner',
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.cleaning_services_outlined),
                                title: Text('Music Cleaner'),
                              ),
                            ),
                          ],
                          icon: Icon(Icons.more_vert, color: textColor),
                        ),
                      ],
                    ),
                  ),

                  // SEARCH BAR
                  Padding(
                    padding: EdgeInsets.only(
                      left: 18,
                      right: 18,
                      bottom:
                          MediaQuery.of(context).viewInsets.bottom > 0 ? 6 : 0,
                    ),
                    child: Container(
                      height: 50,
                      decoration: BoxDecoration(
                        color: _surfaceColor(context),
                        borderRadius: BorderRadius.circular(17),
                        border:
                            Border.all(color: Theme.of(context).dividerColor),
                      ),
                      child: TextField(
                        controller: search,
                        focusNode: _searchFocus,
                        textInputAction: TextInputAction.search,
                        onChanged: _handleSearchChanged,
                        style: TextStyle(fontSize: 14, color: textColor),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            color: accent,
                          ),
                          hintText: 'Search tracks, artists...',
                          hintStyle: TextStyle(color: mutedColor),
                          contentPadding: const EdgeInsets.only(top: 14),
                          suffixIcon: query.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Clear search',
                                  onPressed: _clearSearch,
                                  icon: Icon(
                                    Icons.clear_rounded,
                                    color: mutedColor,
                                  ),
                                )
                              : Icon(
                                  Icons.mic_none_rounded,
                                  color: mutedColor,
                                ),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 15),

                  // MUSIC FILTER TABS
                  SizedBox(
                    height: 45,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding:
                          responsivePagePadding(context, left: 18, right: 18),
                      children: [
                        _tab('Songs', 0),
                        _tab('Favorites', 1),
                        _tab('Recently Played', 2),
                        _tab('Most Played', 3),
                      ],
                    ),
                  ),

                  // LIBRARY TITLE AND ACTIONS
                  Padding(
                    padding: responsivePagePadding(
                      context,
                      left: 20,
                      top: 12,
                      right: 12,
                      bottom: 8,
                    ),
                    child: Row(
                      children: [
                        if (_albumFilter != null)
                          IconButton(
                            tooltip: 'Back to library',
                            onPressed: () =>
                                setState(() => _albumFilter = null),
                            icon: const Icon(Icons.arrow_back_rounded),
                          ),
                        Expanded(
                          child: Text(
                            _albumFilter?.album ??
                                [
                                  'Your library',
                                  'Your Favorites',
                                  'Recently Played',
                                  'Most Played',
                                ][tab],
                            style: TextStyle(
                              color: textColor,
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () {
                            setState(() => reverse = !reverse);
                          },
                          icon: const Icon(Icons.sort, size: 18),
                          label: Text(
                            reverse ? 'Z–A' : 'A–Z',
                            style: TextStyle(color: secondary),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Playlists',
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => PlaylistScreen(
                                  librarySongs: _playlistSongData,
                                  onPlaySong: _playPlaylistSong,
                                ),
                              ),
                            );
                          },
                          icon: Icon(
                            Icons.queue_music,
                            color: secondary,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Scan music',
                          onPressed: _scanSongs,
                          icon: Icon(
                            Icons.refresh_rounded,
                            color: secondary,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // SONG LIST
                  Expanded(
                    child: scanning
                        ? Center(
                            child: CircularProgressIndicator(
                              color: accent,
                            ),
                          )
                        : filtered.isEmpty
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      [
                                        Icons.library_music_outlined,
                                        Icons.favorite_border,
                                        Icons.history,
                                        Icons.bar_chart,
                                      ][tab],
                                      size: 54,
                                      color: secondary,
                                    ),
                                    const SizedBox(height: 12),
                                    Padding(
                                      padding: responsivePagePadding(
                                        context,
                                        left: 28,
                                        right: 28,
                                      ),
                                      child: Text(
                                        scanError ??
                                            [
                                              'No music found on this device',
                                              'No favorite songs yet',
                                              'No recently played songs',
                                              'No most played songs yet',
                                            ][tab],
                                        textAlign: TextAlign.center,
                                        style: TextStyle(color: mutedColor),
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    if (tab == 0)
                                      TextButton.icon(
                                        onPressed: _scanSongs,
                                        icon: const Icon(Icons.refresh),
                                        label: const Text('Scan again'),
                                      ),
                                  ],
                                ),
                              )
                            : RepaintBoundary(
                                child: ListView.builder(
                                  itemExtent: 79,
                                  itemCount: filtered.length,
                                  padding: responsivePagePadding(
                                    context,
                                    left: 14,
                                    top: 2,
                                    right: 14,
                                    bottom: 12,
                                  ),
                                  itemBuilder: (_, i) {
                                    final song = filtered[i];
                                    final index = songs.indexOf(song);
                                    final active = index == selectedSong;
                                    final isFavorite =
                                        favoritePaths.contains(song.path);

                                    return _AnimatedSongTile(
                                      key: ValueKey(song.path),
                                      delay: i < 10 ? i * 35 : 0,
                                      child: Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 8),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: active
                                                ? accent.withValues(
                                                    alpha: isDark ? 0.16 : 0.07,
                                                  )
                                                : _surfaceColor(context),
                                            borderRadius:
                                                BorderRadius.circular(19),
                                            border: Border.all(
                                              color: active
                                                  ? accent.withValues(
                                                      alpha: 0.35,
                                                    )
                                                  : Theme.of(context)
                                                      .dividerColor,
                                            ),
                                          ),
                                          child: Material(
                                            color: Colors.transparent,
                                            borderRadius:
                                                BorderRadius.circular(19),
                                            child: InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(19),
                                              onTap: () => playSong(index),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 9,
                                                ),
                                                child: Row(
                                                  children: [
                                                    _art(song, 53),
                                                    const SizedBox(width: 12),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Text(
                                                            song.title,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              fontSize: 14,
                                                              color: active
                                                                  ? accent
                                                                  : textColor,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                              height: 4),
                                                          Text(
                                                            song.artist,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              color: mutedColor,
                                                              fontSize: 12,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    if (active && playing)
                                                      Padding(
                                                        padding:
                                                            EdgeInsets.only(
                                                          right: 3,
                                                        ),
                                                        child: Icon(
                                                          Icons
                                                              .graphic_eq_rounded,
                                                          color: secondary,
                                                          size: 21,
                                                        ),
                                                      ),
                                                    IconButton(
                                                      visualDensity:
                                                          VisualDensity.compact,
                                                      onPressed: () =>
                                                          _toggleFavorite(song),
                                                      icon: Icon(
                                                        isFavorite
                                                            ? Icons.favorite
                                                            : Icons
                                                                .favorite_border,
                                                        color: isFavorite
                                                            ? Colors.pinkAccent
                                                            : mutedColor,
                                                        size: 20,
                                                      ),
                                                    ),
                                                    IconButton(
                                                      visualDensity:
                                                          VisualDensity.compact,
                                                      onPressed: () =>
                                                          _songMenu(
                                                              context, song),
                                                      icon: Icon(
                                                        Icons.more_horiz,
                                                        color: mutedColor,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                  ),
                ] else ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
                    child: Row(children: [
                      Expanded(
                          child: Text('Profile',
                              style: TextStyle(
                                  color: textColor,
                                  fontSize: 25,
                                  fontWeight: FontWeight.w800))),
                    ]),
                  ),
                  const Expanded(child: ProfileScreen()),
                ],
                if (selectedSong >= 0 && selectedSong < songs.length)
                  _miniPlayer(),
                Padding(
                  padding: responsivePagePadding(
                    context,
                    left: 10,
                    top: 2,
                    right: 10,
                  ),
                  child: NavigationBar(
                    selectedIndex: bottomTab,
                    height: 68,
                    labelBehavior:
                        NavigationDestinationLabelBehavior.alwaysShow,
                    backgroundColor: Colors.transparent,
                    indicatorColor: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: .18),
                    onDestinationSelected: (index) {
                      if (index != bottomTab) {
                        InterstitialAdService.onEligibleNavigation(
                          playbackActive:
                              AudioPlaybackService.instance.isPlaybackActive,
                        );
                      }
                      setState(() {
                        bottomTab = index;
                        if (index == 1) tab = 0;
                        if (index == 2) tab = 1;
                      });
                    },
                    destinations: const [
                      NavigationDestination(
                        icon: Icon(Icons.home_outlined),
                        selectedIcon: Icon(Icons.home_rounded),
                        label: 'Home',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.library_music_outlined),
                        selectedIcon: Icon(Icons.library_music_rounded),
                        label: 'Library',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.favorite_border_rounded),
                        selectedIcon: Icon(Icons.favorite_rounded),
                        label: 'Favorites',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.person_outline_rounded),
                        selectedIcon: Icon(Icons.person_rounded),
                        label: 'Profile',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _art(_Song song, double size) {
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Theme.of(context).colorScheme.primary,
            Theme.of(context).colorScheme.secondary.withValues(alpha: .45),
          ],
        ),
      ),
      child: QueryArtworkWidget(
        id: song.albumId ?? 0,
        type: ArtworkType.ALBUM,
        controller: audioQuery,
        size: (size * 4).round(),
        artworkWidth: size,
        artworkHeight: size,
        artworkBorder: BorderRadius.circular(14),
        nullArtworkWidget: Icon(
          song.icon,
          color: Colors.white.withValues(alpha: .9),
          size: size * .46,
        ),
      ),
    );
  }

  Widget _homeDashboard() {
    final history = libraryReady
        ? LibraryService.instance.recentlyPlayed
        : <Map<String, dynamic>>[];
    final recent = <_Song>[];
    for (final entry in history) {
      final path = entry['path']?.toString();
      final index = songs.indexWhere((song) => song.path == path);
      if (index >= 0) recent.add(songs[index]);
      if (recent.length == 12) break;
    }
    final accent = Theme.of(context).colorScheme.primary;
    final textColor = _textColor(context);
    final muted = _mutedColor(context);

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 12, 12),
        child: Row(children: [
          const Expanded(child: EmuBrandTitle(iconSize: 43)),
          IconButton(
              tooltip: 'Search music',
              onPressed: _openLibrarySearch,
              icon: Icon(Icons.search_rounded, color: textColor)),
          IconButton(
              tooltip: 'Settings',
              onPressed: _openSettings,
              icon: Icon(Icons.settings_outlined, color: textColor)),
        ]),
      ),
      Expanded(
          child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(17, 0, 17, 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: _homeActionCard(
                    title: 'Offline Music',
                    subtitle: '${songs.length} tracks on device',
                    icon: Icons.headphones_rounded,
                    onTap: () => setState(() {
                          bottomTab = 1;
                          tab = 0;
                        }))),
            const SizedBox(width: 12),
            Expanded(
                child: _homeActionCard(
                    title: 'Watch & Play',
                    subtitle: 'Music videos',
                    icon: Icons.play_circle_fill_rounded,
                    onTap: _openWatch)),
          ]),
          const SizedBox(height: 23),
          Row(children: [
            Expanded(
                child: Text('Recently Played',
                    style: TextStyle(
                        color: textColor,
                        fontSize: 18,
                        fontWeight: FontWeight.w800))),
            TextButton(
                onPressed: () => setState(() {
                      bottomTab = 1;
                      tab = 2;
                    }),
                child: const Text('See All'))
          ]),
          const SizedBox(height: 5),
          if (recent.isEmpty)
            Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surface
                        .withValues(alpha: .7),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                        color: Theme.of(context)
                            .dividerColor
                            .withValues(alpha: .5))),
                child: Row(children: [
                  Icon(Icons.history_rounded, color: accent),
                  const SizedBox(width: 11),
                  Expanded(
                      child: Text(
                          'Your recently played songs will show up here.',
                          style: TextStyle(color: muted, fontSize: 12)))
                ]))
          else
            SizedBox(
                height: 153,
                child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: recent.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (context, index) {
                      final song = recent[index];
                      return SizedBox(
                          width: 112,
                          child: InkWell(
                              borderRadius: BorderRadius.circular(15),
                              onTap: () => playSong(songs.indexOf(song)),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    ClipRRect(
                                        borderRadius: BorderRadius.circular(15),
                                        child: _art(song, 108)),
                                    const SizedBox(height: 7),
                                    Text(song.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            color: textColor,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700)),
                                    Text(song.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            color: muted, fontSize: 10))
                                  ])));
                    })),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
                child: Text('Your music',
                    style: TextStyle(
                        color: textColor,
                        fontSize: 18,
                        fontWeight: FontWeight.w800))),
            TextButton(
                onPressed: () => setState(() {
                      bottomTab = 1;
                      tab = 0;
                    }),
                child: const Text('Open Library'))
          ]),
          Text('Play from your offline collection, favorites, and playlists.',
              style: TextStyle(color: muted, fontSize: 12)),
        ]),
      )),
    ]);
  }

  Widget _homeActionCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: colors.primary.withValues(
                  alpha: theme.brightness == Brightness.dark ? .16 : .08,
                ),
                blurRadius: 13,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: SizedBox(
            height: 104,
            child: Padding(
              padding: const EdgeInsets.all(13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(icon, color: colors.onPrimaryContainer, size: 25),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onPrimaryContainer,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color:
                              colors.onPrimaryContainer.withValues(alpha: .8),
                          fontSize: 9,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tab(String label, int index) {
    final selected = tab == index;
    final textColor = _textColor(context);
    final accent = Theme.of(context).colorScheme.primary;

    return Padding(
      padding: responsivePagePadding(context, left: 0, right: 9),
      child: GestureDetector(
        onTap: () => setState(() {
          tab = index;
          _albumFilter = null;
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          padding: responsivePagePadding(
            context,
            left: 18,
            top: 11,
            right: 18,
            bottom: 11,
          ),
          decoration: BoxDecoration(
            gradient: selected
                ? LinearGradient(
                    colors: [accent, accent.withValues(alpha: .72)],
                  )
                : null,
            color: selected ? null : _surfaceColor(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? Colors.white.withValues(alpha: .22)
                  : Theme.of(context).dividerColor,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : textColor,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }

  // SAMPLE 3 MINI PLAYER — compact controls with prominent play/pause.
  Widget _miniPlayer() {
    final song = songs[selectedSong];
    final theme = Theme.of(context);
    final textColor = theme.colorScheme.onSurface;
    final mutedColor = textColor.withValues(alpha: .72);
    final accent = _dynamicArtworkColor ?? theme.colorScheme.primary;
    final accentForeground =
        accent.computeLuminance() > .5 ? Colors.black : Colors.white;

    return Padding(
      padding: responsivePagePadding(
        context,
        left: 12,
        top: 5,
        right: 12,
        bottom: 9,
      ),
      child: LiquidGlassInfoCard(
        primaryColor: _infoCardArtworkColor,
        secondaryColor: _infoCardArtworkSecondaryColor,
        batterySaver: AppThemeController.instance.batterySaver,
        reduceEffects: true,
        onTap: _openPlayer,
        child: StreamBuilder<PlayerState>(
          stream: audioPlayer.playerStateStream,
          initialData: audioPlayer.playerState,
          builder: (context, playerSnapshot) {
            final isPlaying =
                playerSnapshot.data?.playing ?? audioPlayer.playing;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 11, 14, 0),
                  child: Row(
                    children: [
                      Icon(
                        Icons.graphic_eq_rounded,
                        color: textColor.withValues(alpha: .8),
                        size: 15,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        isPlaying ? 'NOW PLAYING' : 'PAUSED',
                        style: TextStyle(
                          color: textColor.withValues(alpha: .78),
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Tap for full player',
                        style: TextStyle(
                          color: textColor.withValues(alpha: .58),
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 7, 9),
                  child: Row(
                    children: [
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        child: ClipRRect(
                          key: ValueKey(song.path),
                          borderRadius: BorderRadius.circular(13),
                          child: _art(song, 52),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              song.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: textColor,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              song.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: mutedColor, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Previous track',
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 34,
                          height: 42,
                        ),
                        onPressed: previousSong,
                        icon: Icon(
                          Icons.skip_previous_rounded,
                          color: textColor,
                          size: 25,
                        ),
                      ),
                      const SizedBox(width: 3),
                      IconButton(
                        tooltip: isPlaying ? 'Pause' : 'Play',
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 48,
                          height: 48,
                        ),
                        onPressed: togglePlayback,
                        icon: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: 43,
                          height: 43,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: [accent, accent.withValues(alpha: .72)],
                            ),
                          ),
                          child: Icon(
                            isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: accentForeground,
                            size: 27,
                          ),
                        ),
                      ),
                      const SizedBox(width: 3),
                      IconButton(
                        tooltip: 'Next track',
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 34,
                          height: 42,
                        ),
                        onPressed: nextSong,
                        icon: Icon(
                          Icons.skip_next_rounded,
                          color: textColor,
                          size: 25,
                        ),
                      ),
                    ],
                  ),
                ),
                StreamBuilder<Duration>(
                  stream: audioPlayer.positionStream,
                  builder: (context, snapshot) {
                    final duration = audioPlayer.duration ?? Duration.zero;
                    final position = snapshot.data ?? Duration.zero;
                    final value = duration.inMilliseconds <= 0
                        ? 0.0
                        : (position.inMilliseconds / duration.inMilliseconds)
                            .clamp(0.0, 1.0)
                            .toDouble();

                    return LinearProgressIndicator(
                      value: value,
                      minHeight: 3,
                      backgroundColor: mutedColor.withValues(alpha: .14),
                      color: accent,
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // SOLID FULL PLAYER MODAL
  void _openPlayer() {
    if (selectedSong < 0 || selectedSong >= songs.length) return;
    Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, __, ___) => FullPlayerScreen(
          player: audioPlayer,
          tracks: songs
              .map((song) => PlayerTrackInfo(
                    title: song.title,
                    artist: song.artist,
                    path: song.path,
                  ))
              .toList(growable: false),
          initialIndex: audioPlayer.currentIndex ?? selectedSong,
          artworkBuilder: (index, size) => _art(songs[index], size),
          isFavorite: (path) => favoritePaths.contains(path),
          onToggleFavorite: (path) async {
            await LibraryService.instance.toggleFavorite(path);
            if (mounted) setState(() {});
          },
          onVisualizer: (index) {
            if (index >= 0 && index < songs.length) {
              _openVisualizer(songs[index]);
            }
          },
          onEqualizer: _openEqualizer,
          onTogglePlayback: togglePlayback,
          onNext: nextSong,
          onPrevious: previousSong,
          onToggleShuffle: _toggleShuffle,
          onCycleRepeat: _cycleRepeat,
        ),
      ),
    );
  }

  void _showPendingPlayer() {
    if (!_pendingNotificationOpen || selectedSong < 0) return;
    _pendingNotificationOpen = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openPlayer();
    });
  }

  // SLEEP TIMER — pauses playback after the selected duration.
  void _startSleepTimer(Duration duration) {
    _sleepTimer?.cancel();
    _sleepTimerEnd = DateTime.now().add(duration);

    _sleepTimer = Timer(duration, () async {
      _sleepTimer = null;
      _sleepTimerEnd = null;
      try {
        await AudioPlaybackService.instance.handler.pause();
      } catch (e) {
        debugPrint('Sleep timer pause failed: $e');
      }
      if (!mounted) return;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sleep timer finished. Playback paused.')),
      );
    });

    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Sleep timer set for ${_formatTimerDuration(duration)}.',
          ),
        ),
      );
    }
  }

  void _cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTimerEnd = null;
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Sleep timer cancelled.')));
    }
  }

  String _formatTimerDuration(Duration duration) {
    if (duration.inHours > 0) {
      final minutes = duration.inMinutes.remainder(60);
      return minutes == 0
          ? '${duration.inHours} hour${duration.inHours == 1 ? '' : 's'}'
          : '${duration.inHours}h ${minutes}m';
    }
    return '${duration.inMinutes} minutes';
  }

  Future<void> _showSleepTimer() async {
    final remaining = _sleepTimerEnd?.difference(DateTime.now());
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _surfaceColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: responsivePagePadding(
              context,
              left: 18,
              top: 14,
              right: 18,
              bottom: 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: _mutedColor(sheetContext).withValues(alpha: .4),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                const SizedBox(height: 16),
                Icon(
                  Icons.bedtime_rounded,
                  size: 38,
                  color: Theme.of(sheetContext).colorScheme.secondary,
                ),
                const SizedBox(height: 8),
                Text(
                  'Sleep Timer',
                  style: TextStyle(
                    color: _textColor(sheetContext),
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  remaining != null && remaining > Duration.zero
                      ? 'Active · ${_formatTimerDuration(remaining)} remaining'
                      : 'Music will pause automatically when time is up.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _mutedColor(sheetContext),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 9,
                  runSpacing: 9,
                  alignment: WrapAlignment.center,
                  children: [
                    _timerChoice(sheetContext, '5 min', 5),
                    _timerChoice(sheetContext, '15 min', 15),
                    _timerChoice(sheetContext, '30 min', 30),
                    _timerChoice(sheetContext, '45 min', 45),
                    _timerChoice(sheetContext, '1 hour', 60),
                    _timerChoice(sheetContext, '2 hours', 120),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          _showCustomSleepTimer();
                        },
                        icon: const Icon(Icons.access_time_rounded),
                        label: const Text('Custom'),
                      ),
                    ),
                    if (_sleepTimer != null) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () {
                            Navigator.pop(sheetContext);
                            _cancelSleepTimer();
                          },
                          icon: const Icon(Icons.close_rounded),
                          label: const Text('Cancel timer'),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _timerChoice(BuildContext sheetContext, String label, int minutes) {
    return SizedBox(
      width: 96,
      child: OutlinedButton(
        onPressed: () {
          Navigator.pop(sheetContext);
          _startSleepTimer(Duration(minutes: minutes));
        },
        child: Text(label),
      ),
    );
  }

  Future<void> _showCustomSleepTimer() async {
    final controller = TextEditingController();
    final minutes = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Custom sleep timer'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Minutes',
            hintText: 'For example, 25',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final value = int.tryParse(controller.text.trim());
              if (value == null || value < 1 || value > 1440) {
                ScaffoldMessenger.of(dialogContext).showSnackBar(
                  const SnackBar(
                    content: Text('Enter a value from 1 to 1440 minutes.'),
                  ),
                );
                return;
              }
              Navigator.pop(dialogContext, value);
            },
            child: const Text('Start timer'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (minutes != null && mounted) {
      _startSleepTimer(Duration(minutes: minutes));
    }
  }

  // SONG ACTION MENU
  void _songMenu(BuildContext context, _Song song) {
    final isFavorite = favoritePaths.contains(song.path);

    void showPending(String feature) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$feature will be enabled in the next update.'),
          duration: const Duration(seconds: 2),
        ),
      );
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: _surfaceColor(context),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: _mutedColor(sheetContext).withValues(alpha: .4),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: _art(song, 48),
                  title: Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    tooltip: 'Play now',
                    icon: Icon(
                      Icons.play_circle_fill_rounded,
                      color: Theme.of(context).colorScheme.secondary,
                      size: 30,
                    ),
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      playSong(songs.indexOf(song));
                    },
                  ),
                ),
                const Divider(height: 8),
                _songActionTile(
                  icon: Icons.skip_next_rounded,
                  title: 'Play Next',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    showPending('Play Next');
                  },
                ),
                _songActionTile(
                  icon: Icons.playlist_add_rounded,
                  title: 'Add to Playlist',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PlaylistScreen(
                          librarySongs: _playlistSongData,
                          onPlaySong: _playPlaylistSong,
                          initialSongPath: song.path,
                        ),
                      ),
                    );
                  },
                ),
                _songActionTile(
                  icon: isFavorite ? Icons.favorite : Icons.favorite_border,
                  title:
                      isFavorite ? 'Remove from Favorites' : 'Add to Favorites',
                  iconColor: Colors.pinkAccent,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _toggleFavorite(song);
                  },
                ),
                _songActionTile(
                  icon: Icons.notifications_active_outlined,
                  title: 'Set as Ringtone',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    unawaited(_openRingtoneTrimmer(song));
                  },
                ),
                _songActionTile(
                  icon: Icons.album_outlined,
                  title: 'Go to Album',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _openAlbum(song);
                  },
                ),
                _songActionTile(
                  icon: Icons.share_outlined,
                  title: 'Share Song',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    unawaited(_shareSong(song));
                  },
                ),
                _songActionTile(
                  icon: Icons.edit_outlined,
                  title: 'Rename Song',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    unawaited(_renameSong(song));
                  },
                ),
                _songActionTile(
                  icon: Icons.delete_outline_rounded,
                  title: 'Delete Song',
                  iconColor: Colors.redAccent,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    unawaited(_deleteSong(song));
                  },
                ),
                const Divider(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _songActionTile(
                        icon: Icons.equalizer_rounded,
                        title: 'Equalizer',
                        onTap: () {
                          Navigator.pop(sheetContext);
                          _openEqualizer();
                        },
                      ),
                    ),
                    Expanded(
                      child: _songActionTile(
                        icon: Icons.bedtime_outlined,
                        title: 'Sleep Timer',
                        onTap: () {
                          Navigator.pop(sheetContext);
                          _showSleepTimer();
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _songActionTile({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
    Color? iconColor,
  }) {
    return ListTile(
      dense: true,
      visualDensity: const VisualDensity(vertical: -1),
      leading: Icon(icon, color: iconColor ?? _mutedColor(context)),
      title: Text(
        title,
        style: TextStyle(color: _textColor(context), fontSize: 14),
      ),
      onTap: onTap,
    );
  }
}

class _AnimatedSongTile extends StatelessWidget {
  final Widget child;
  final int delay;

  const _AnimatedSongTile({super.key, required this.child, this.delay = 0});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + delay),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 14 * (1 - value)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

// SONG MODEL

class _Song {
  final int id;
  final int? albumId;
  final String title;
  final String artist;
  final String album;
  final IconData icon;
  final String path;
  final String? uri;
  final Duration duration;

  _Song({
    required this.id,
    required this.albumId,
    required this.title,
    required this.artist,
    required this.album,
    required this.icon,
    required this.path,
    required this.uri,
    required this.duration,
  }) : searchIndex = '$title $artist $album'.toLowerCase();

  final String searchIndex;
}

class _ArtworkPalette {
  const _ArtworkPalette(this.primary, this.secondary);

  final Color primary;
  final Color secondary;
}
