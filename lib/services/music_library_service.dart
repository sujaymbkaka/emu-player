import 'package:on_audio_query/on_audio_query.dart';

class LocalMusicFile {
  const LocalMusicFile({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.path,
    required this.displayName,
    required this.extension,
    required this.size,
    required this.durationMs,
    required this.albumId,
    required this.uri,
  });

  factory LocalMusicFile.fromSongModel(SongModel song) {
    final extension = song.fileExtension.toLowerCase().replaceFirst('.', '');
    return LocalMusicFile(
      id: song.id,
      title: song.title,
      artist: song.artist ?? '',
      album: song.album ?? '',
      path: song.data,
      displayName: song.displayName,
      extension: extension,
      size: song.size,
      durationMs: song.duration,
      albumId: song.albumId,
      uri: song.uri,
    );
  }

  final int id;
  final String title;
  final String artist;
  final String album;
  final String path;
  final String displayName;
  final String extension;
  final int size;
  final int? durationMs;
  final int? albumId;
  final String? uri;
}

class MusicLibraryService {
  MusicLibraryService._();

  static final MusicLibraryService instance = MusicLibraryService._();

  final OnAudioQuery audioQuery = OnAudioQuery();
  bool? _startupPermissionResult;

  Future<bool> ensurePermission() async {
    final startupResult = _startupPermissionResult;
    _startupPermissionResult = null;
    if (startupResult != null) return startupResult;

    return _requestPermission();
  }

  Future<bool> prepareForStartup() async {
    final granted = await _requestPermission();
    _startupPermissionResult = granted;
    return granted;
  }

  Future<bool> _requestPermission() async {
    final hasPermission = await audioQuery.permissionsStatus();
    return hasPermission || await audioQuery.permissionsRequest();
  }

  Future<List<LocalMusicFile>> scanSongs() async {
    final result = await audioQuery.querySongs(
      sortType: SongSortType.DATE_ADDED,
      orderType: OrderType.DESC_OR_GREATER,
      uriType: UriType.EXTERNAL,
      ignoreCase: true,
    );
    return result.map(LocalMusicFile.fromSongModel).toList(growable: false);
  }
}
