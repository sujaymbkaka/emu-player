import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:on_audio_query/on_audio_query.dart';

import 'music_library_service.dart';

enum MusicFileIssueType {
  missing,
  unavailable,
  zeroBytes,
  unsupported,
  unreadable,
  validationUnavailable,
}

class MusicFileIssue {
  const MusicFileIssue(this.file, this.type, this.details);

  final LocalMusicFile file;
  final MusicFileIssueType type;
  final String details;
}

class MusicFileInspection {
  const MusicFileInspection({
    required this.file,
    required this.sizeBytes,
    required this.hash,
    required this.artworkAvailable,
    required this.issue,
  });

  final LocalMusicFile file;
  final int? sizeBytes;
  final String? hash;
  final bool? artworkAvailable;
  final MusicFileIssue? issue;
}

class DuplicateMusicGroup {
  const DuplicateMusicGroup({
    required this.files,
    required this.matchReason,
    required this.exactContentMatch,
  });

  final List<MusicFileInspection> files;
  final String matchReason;
  final bool exactContentMatch;

  int get estimatedDuplicateBytes {
    final sorted = files.toList()
      ..sort(
        (a, b) => (b.sizeBytes ?? 0).compareTo(a.sizeBytes ?? 0),
      );
    return sorted.isEmpty
        ? 0
        : sorted.skip(1).fold<int>(0, (total, file) {
            return total + (file.sizeBytes ?? 0);
          });
  }
}

class MusicStorageReport {
  const MusicStorageReport({
    required this.indexedFiles,
    required this.totalBytes,
    required this.bytesByFormat,
    required this.countByFormat,
    required this.estimatedBytes,
  });

  final int indexedFiles;
  final int totalBytes;
  final Map<String, int> bytesByFormat;
  final Map<String, int> countByFormat;
  final bool estimatedBytes;
}

class MusicCleanerReport {
  const MusicCleanerReport({
    required this.inspections,
    required this.duplicateGroups,
    required this.missingArtwork,
    required this.issues,
    required this.storage,
  });

  final List<MusicFileInspection> inspections;
  final List<DuplicateMusicGroup> duplicateGroups;
  final List<MusicFileInspection> missingArtwork;
  final List<MusicFileIssue> issues;
  final MusicStorageReport storage;
}

class MusicScanCancelled implements Exception {
  const MusicScanCancelled();
}

class MusicCleanerService {
  MusicCleanerService._();

  static final MusicCleanerService instance = MusicCleanerService._();

  static const MethodChannel _channel =
      MethodChannel('com.emuplayer.app/music_cleaner');

  static const Set<String> _supportedExtensions = <String>{
    'aac',
    'amr',
    'flac',
    'm4a',
    'mp3',
    'ogg',
    'opus',
    'wav',
  };

  Future<Map<int, bool?>> refreshArtworkStatus(
    List<LocalMusicFile> files, {
    required OnAudioQuery audioQuery,
  }) async {
    final statusByFile = <int, bool?>{};
    final artworkByAlbum = <int, bool>{};
    for (final file in files) {
      final albumId = file.albumId;
      if (albumId == null) {
        statusByFile[file.id] = null;
        continue;
      }
      final cached = artworkByAlbum[albumId];
      if (cached != null) {
        statusByFile[file.id] = cached;
        continue;
      }
      try {
        final artwork = await audioQuery.queryArtwork(
          albumId,
          ArtworkType.ALBUM,
          size: 64,
          quality: 40,
        );
        final available = artwork != null && artwork.isNotEmpty;
        artworkByAlbum[albumId] = available;
        statusByFile[file.id] = available;
      } catch (error) {
        debugPrint('Artwork refresh failed for album $albumId: $error');
        statusByFile[file.id] = null;
      }
    }
    return statusByFile;
  }

  Future<MusicCleanerReport> analyze(
    List<LocalMusicFile> files, {
    required OnAudioQuery audioQuery,
    required ValueChanged<double> onProgress,
    required bool Function() isCancelled,
  }) async {
    void checkCancelled() {
      if (isCancelled()) throw const MusicScanCancelled();
    }

    checkCancelled();
    onProgress(0.01);
    final inspections = <MusicFileInspection>[];
    final albums = files.map((file) => file.albumId).whereType<int>().toSet();
    final artworkByAlbum = <int, bool?>{};
    for (final albumId in albums) {
      checkCancelled();
      try {
        final artwork = await audioQuery.queryArtwork(
          albumId,
          ArtworkType.ALBUM,
          size: 64,
          quality: 40,
        );
        artworkByAlbum[albumId] = artwork != null && artwork.isNotEmpty;
      } on PlatformException {
        // A failed artwork query is unknown, not proof that the artwork is missing.
        artworkByAlbum[albumId] = null;
      } catch (error) {
        debugPrint('Artwork lookup failed for album $albumId: $error');
        artworkByAlbum[albumId] = null;
      }
      if (albums.isNotEmpty) {
        onProgress(0.02 + (artworkByAlbum.length / albums.length) * 0.1);
      }
    }

    for (var index = 0; index < files.length; index++) {
      checkCancelled();
      final file = files[index];
      final statResult = await _inspectFile(file);
      var issue = statResult.issue;
      final size = statResult.sizeBytes;
      String? hash;

      if (issue == null && size == 0) {
        issue = MusicFileIssue(
          file,
          MusicFileIssueType.zeroBytes,
          'The indexed audio file has no content.',
        );
      }

      if (issue == null && !_supportedExtensions.contains(file.extension)) {
        issue = MusicFileIssue(
          file,
          MusicFileIssueType.unsupported,
          'The .${file.extension.isEmpty ? 'unknown' : file.extension} format is not supported by this cleaner.',
        );
      }

      if (issue == null) {
        final validation = await _validateAudio(file);
        if (validation == 'unreadable') {
          issue = MusicFileIssue(
            file,
            MusicFileIssueType.unreadable,
            'Android could not read an audio stream from this file.',
          );
        } else if (validation == 'unsupported') {
          issue = MusicFileIssue(
            file,
            MusicFileIssueType.unsupported,
            'The file does not contain a supported audio stream.',
          );
        } else if (validation == null) {
          issue = MusicFileIssue(
            file,
            MusicFileIssueType.validationUnavailable,
            'Audio validation was unavailable; this file is not marked corrupted.',
          );
        }
      }

      final artStatus =
          file.albumId == null ? null : artworkByAlbum[file.albumId];
      inspections.add(
        MusicFileInspection(
          file: file,
          sizeBytes: size,
          hash: hash,
          artworkAvailable: artStatus,
          issue: issue,
        ),
      );
      onProgress(
        0.12 + ((index + 1) / (files.isEmpty ? 1 : files.length)) * 0.58,
      );
    }

    final bySize = <int, List<int>>{};
    for (var index = 0; index < inspections.length; index++) {
      final size = inspections[index].sizeBytes;
      if (size != null && size > 0) {
        bySize.putIfAbsent(size, () => <int>[]).add(index);
      }
    }
    final hashCandidates = bySize.values
        .where((indexes) => indexes.length > 1)
        .expand((indexes) => indexes)
        .toSet()
        .toList(growable: false);
    var hashesCompleted = 0;
    for (final index in hashCandidates) {
      checkCancelled();
      final inspection = inspections[index];
      try {
        final digest =
            await sha256.bind(File(inspection.file.path).openRead()).first;
        inspections[index] = MusicFileInspection(
          file: inspection.file,
          sizeBytes: inspection.sizeBytes,
          hash: digest.toString(),
          artworkAvailable: inspection.artworkAvailable,
          issue: inspection.issue,
        );
      } on FileSystemException catch (error) {
        if (inspections[index].issue == null) {
          inspections[index] = MusicFileInspection(
            file: inspection.file,
            sizeBytes: inspection.sizeBytes,
            hash: null,
            artworkAvailable: inspection.artworkAvailable,
            issue: MusicFileIssue(
              inspection.file,
              MusicFileIssueType.unavailable,
              error.message,
            ),
          );
        }
      }
      hashesCompleted++;
      onProgress(
        0.70 + (hashesCompleted / hashCandidates.length) * 0.15,
      );
    }

    checkCancelled();
    final duplicateGroups = findDuplicateGroups(inspections);
    final missingArtwork = inspections
        .where((item) => item.artworkAvailable == false)
        .toList(growable: false);
    final issues = inspections
        .where((item) => item.issue != null)
        .map((item) => item.issue!)
        .toList(growable: false);
    final storage = _storageReport(inspections, files.length);
    onProgress(1);
    return MusicCleanerReport(
      inspections: List<MusicFileInspection>.unmodifiable(inspections),
      duplicateGroups: duplicateGroups,
      missingArtwork: missingArtwork,
      issues: issues,
      storage: storage,
    );
  }

  static List<DuplicateMusicGroup> findDuplicateGroups(
    List<MusicFileInspection> files,
  ) {
    final groups = <DuplicateMusicGroup>[];
    final assigned = <int>{};
    final byHash = <String, List<int>>{};
    for (var index = 0; index < files.length; index++) {
      final hash = files[index].hash;
      if (hash != null) byHash.putIfAbsent(hash, () => <int>[]).add(index);
    }
    for (final indexes in byHash.values.where((group) => group.length > 1)) {
      groups.add(
        DuplicateMusicGroup(
          files: indexes.map((index) => files[index]).toList(growable: false),
          matchReason: 'Identical SHA-256 file contents',
          exactContentMatch: true,
        ),
      );
      assigned.addAll(indexes);
    }

    final remaining = <int>[
      for (var index = 0; index < files.length; index++)
        if (!assigned.contains(index)) index,
    ];
    final metadataBuckets = <String, List<int>>{};
    for (final index in remaining) {
      final file = files[index].file;
      final title = _normalize(file.title);
      final artist = _normalize(file.artist);
      if (title.isEmpty || artist.isEmpty) continue;
      final key = '$title|$artist';
      metadataBuckets.putIfAbsent(key, () => <int>[]).add(index);
    }
    for (final bucket in metadataBuckets.values) {
      final ordered = bucket.toList()
        ..sort((a, b) => (files[a].file.durationMs ?? 0)
            .compareTo(files[b].file.durationMs ?? 0));
      final cluster = <int>[];
      int? firstDuration;
      for (final index in ordered) {
        final duration = files[index].file.durationMs;
        if (duration == null || duration <= 0) continue;
        if (firstDuration != null && duration - firstDuration > 2000) {
          _addMetadataGroup(groups, cluster, files, assigned);
          cluster.clear();
          firstDuration = null;
        }
        firstDuration ??= duration;
        cluster.add(index);
      }
      _addMetadataGroup(groups, cluster, files, assigned);
    }

    final nameBuckets = <String, List<int>>{};
    for (final index in remaining) {
      if (assigned.contains(index)) continue;
      final inspection = files[index];
      final baseName = _normalize(
        inspection.file.displayName.replaceFirst(RegExp(r'\.[^.]+$'), ''),
      );
      final size = inspection.sizeBytes;
      final duration = inspection.file.durationMs;
      if (baseName.isEmpty || size == null || duration == null) continue;
      final key = '$baseName|$size|${duration ~/ 1000}';
      nameBuckets.putIfAbsent(key, () => <int>[]).add(index);
    }
    for (final indexes
        in nameBuckets.values.where((group) => group.length > 1)) {
      groups.add(
        DuplicateMusicGroup(
          files: indexes.map((index) => files[index]).toList(growable: false),
          matchReason: 'Matching filename, size, and duration',
          exactContentMatch: false,
        ),
      );
    }
    return List<DuplicateMusicGroup>.unmodifiable(groups);
  }

  static void _addMetadataGroup(
    List<DuplicateMusicGroup> groups,
    List<int> indexes,
    List<MusicFileInspection> files,
    Set<int> assigned,
  ) {
    if (indexes.length < 2) return;
    groups.add(
      DuplicateMusicGroup(
        files: indexes.map((index) => files[index]).toList(growable: false),
        matchReason:
            'Matching title, artist, and duration (possible duplicates)',
        exactContentMatch: false,
      ),
    );
    assigned.addAll(indexes);
  }

  static String _normalize(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  Future<String?> _validateAudio(LocalMusicFile file) async {
    try {
      return await _channel.invokeMethod<String>(
        'validateAudio',
        <String, Object?>{
          'id': file.id,
          'uri': file.uri,
        },
      );
    } on PlatformException catch (error) {
      debugPrint('Audio validation failed for ${file.path}: ${error.message}');
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<({int? sizeBytes, MusicFileIssue? issue})> _inspectFile(
    LocalMusicFile file,
  ) async {
    try {
      final stat = await File(file.path).stat();
      if (stat.type == FileSystemEntityType.notFound) {
        return (
          sizeBytes: null,
          issue: MusicFileIssue(
            file,
            MusicFileIssueType.missing,
            'The indexed file path no longer exists.',
          ),
        );
      }
      if (stat.type != FileSystemEntityType.file) {
        return (
          sizeBytes: null,
          issue: MusicFileIssue(
            file,
            MusicFileIssueType.unavailable,
            'The indexed path is not a readable file.',
          ),
        );
      }
      return (sizeBytes: stat.size, issue: null);
    } on FileSystemException catch (error) {
      final missing = error.osError?.errorCode == 2;
      return (
        sizeBytes: null,
        issue: MusicFileIssue(
          file,
          missing ? MusicFileIssueType.missing : MusicFileIssueType.unavailable,
          missing
              ? 'The indexed file path no longer exists.'
              : 'The indexed file could not be accessed: ${error.message}',
        ),
      );
    }
  }

  MusicStorageReport _storageReport(
    List<MusicFileInspection> inspections,
    int totalIndexed,
  ) {
    final bytesByFormat = <String, int>{
      for (final format in <String>['MP3', 'WAV', 'FLAC', 'AAC', 'M4A', 'OGG'])
        format: 0,
    };
    final countByFormat = <String, int>{
      for (final format in <String>['MP3', 'WAV', 'FLAC', 'AAC', 'M4A', 'OGG'])
        format: 0,
    };
    var totalBytes = 0;
    var estimated = inspections.any(
      (inspection) =>
          inspection.sizeBytes == null ||
          inspection.issue?.type == MusicFileIssueType.unavailable,
    );
    for (final inspection in inspections) {
      final extension = inspection.file.extension.toUpperCase();
      final format = extension.isEmpty ? 'Other' : extension;
      countByFormat.update(format, (count) => count + 1, ifAbsent: () => 1);
      final bytes = inspection.sizeBytes;
      if (bytes == null) {
        estimated = true;
        continue;
      }
      bytesByFormat.update(
        format,
        (total) => total + bytes,
        ifAbsent: () => bytes,
      );
      totalBytes += bytes;
    }
    return MusicStorageReport(
      indexedFiles: totalIndexed,
      totalBytes: totalBytes,
      bytesByFormat: Map<String, int>.unmodifiable(bytesByFormat),
      countByFormat: Map<String, int>.unmodifiable(countByFormat),
      estimatedBytes: estimated,
    );
  }
}
