import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class LibraryService {
  LibraryService._();

  static final LibraryService instance = LibraryService._();

  static const String _favoritesKey = 'emu_favorites';
  static const String _recentKey = 'emu_recently_played';
  static const String _countsKey = 'emu_play_counts';
  static const String _lyricsKey = 'emu_song_lyrics';
  static const String _lastPlayedKey = 'emu_last_played_path';

  late SharedPreferences _prefs;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _prefs = await SharedPreferences.getInstance();
    _initialized = true;
  }

  void _checkInit() {
    if (!_initialized) {
      throw StateError('LibraryService.init() must be called first.');
    }
  }

  Set<String> get favorites {
    _checkInit();
    return (_prefs.getStringList(_favoritesKey) ?? []).toSet();
  }

  bool isFavorite(String path) {
    return favorites.contains(path);
  }

  String? lyricsFor(String path) {
    _checkInit();
    return _savedLyrics()[path];
  }

  String? get lastPlayedPath {
    _checkInit();
    return _prefs.getString(_lastPlayedKey);
  }

  Future<void> rememberLastPlayedPath(String path) async {
    _checkInit();
    await _prefs.setString(_lastPlayedKey, path);
  }

  Future<void> saveLyrics(String path, String lyrics) async {
    _checkInit();
    final saved = _savedLyrics();
    final value = lyrics.trim();
    if (value.isEmpty) {
      saved.remove(path);
    } else {
      saved[path] = value;
    }

    if (saved.isEmpty) {
      await _prefs.remove(_lyricsKey);
    } else {
      await _prefs.setString(_lyricsKey, jsonEncode(saved));
    }
  }

  Map<String, String> _savedLyrics() {
    final raw = _prefs.getString(_lyricsKey);
    if (raw == null) return <String, String>{};

    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('Stored lyrics are not a JSON object.');
    }

    final saved = <String, String>{};
    for (final entry in decoded.entries) {
      if (entry.key is! String || entry.value is! String) {
        throw const FormatException('Stored lyrics contain invalid entries.');
      }
      saved[entry.key as String] = entry.value as String;
    }
    return saved;
  }

  Future<bool> toggleFavorite(String path) async {
    _checkInit();

    final current = favorites;

    if (current.contains(path)) {
      current.remove(path);
    } else {
      current.add(path);
    }

    return _prefs.setStringList(_favoritesKey, current.toList());
  }

  Future<void> forgetSong(String path) async {
    _checkInit();

    if (lastPlayedPath == path) {
      await _prefs.remove(_lastPlayedKey);
    }

    final currentFavorites = favorites..remove(path);
    await _prefs.setStringList(_favoritesKey, currentFavorites.toList());

    final history = recentlyPlayed..removeWhere((item) => item['path'] == path);
    await _prefs.setString(_recentKey, jsonEncode(history));

    final counts = playCounts..remove(path);
    await _prefs.setString(_countsKey, jsonEncode(counts));
  }

  List<Map<String, dynamic>> get recentlyPlayed {
    _checkInit();

    final raw = _prefs.getString(_recentKey);
    if (raw == null) return [];

    try {
      final decoded = jsonDecode(raw) as List;
      return decoded.map((item) => Map<String, dynamic>.from(item)).toList();
    } catch (_) {
      return [];
    }
  }

  Map<String, int> get playCounts {
    _checkInit();

    final raw = _prefs.getString(_countsKey);
    if (raw == null) return {};

    try {
      final decoded = jsonDecode(raw) as Map;
      return decoded.map(
        (key, value) => MapEntry(key.toString(), value as int),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> recordPlay({
    required String path,
    required String title,
    required String artist,
  }) async {
    _checkInit();

    final counts = playCounts;
    counts[path] = (counts[path] ?? 0) + 1;

    await _prefs.setString(_countsKey, jsonEncode(counts));

    final history = recentlyPlayed;

    history.removeWhere((item) => item['path'] == path);

    history.insert(0, {
      'path': path,
      'title': title,
      'artist': artist,
      'playedAt': DateTime.now().toIso8601String(),
    });

    // Keep the latest 100 tracks.
    if (history.length > 100) {
      history.removeRange(100, history.length);
    }

    await _prefs.setString(_recentKey, jsonEncode(history));
  }

  List<String> get mostPlayedPaths {
    final counts = playCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return counts.map((entry) => entry.key).toList();
  }

  Future<void> clearHistory() async {
    _checkInit();
    await _prefs.remove(_recentKey);
  }
}
