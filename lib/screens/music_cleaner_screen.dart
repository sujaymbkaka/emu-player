import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/audio_playback_service.dart';
import '../services/library_service.dart';
import '../services/media_actions_service.dart';
import '../services/music_cleaner_service.dart';
import '../services/music_library_service.dart';
import '../widgets/emu_brand_title.dart';

class MusicCleanerScreen extends StatefulWidget {
  const MusicCleanerScreen({
    required this.initialFiles,
    required this.onLibraryChanged,
    super.key,
  });

  final List<LocalMusicFile> initialFiles;
  final Future<void> Function() onLibraryChanged;

  @override
  State<MusicCleanerScreen> createState() => _MusicCleanerScreenState();
}

class _MusicCleanerScreenState extends State<MusicCleanerScreen> {
  static const _lastScanKey = 'emu_music_cleaner_last_scan';

  final _scanner = MusicLibraryService.instance;
  final _cleaner = MusicCleanerService.instance;
  MusicCleanerReport? _report;
  DateTime? _lastScan;
  bool _scanning = false;
  bool _permissionDenied = false;
  bool _cancelRequested = false;
  double _progress = 0;
  String _progressLabel = '';
  String? _scanError;

  @override
  void initState() {
    super.initState();
    _loadLastScan();
  }

  Future<void> _loadLastScan() async {
    final value =
        (await SharedPreferences.getInstance()).getString(_lastScanKey);
    if (!mounted || value == null) return;
    setState(() => _lastScan = DateTime.tryParse(value));
  }

  Future<void> _scan() async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      _cancelRequested = false;
      _permissionDenied = false;
      _scanError = null;
      _progress = 0;
      _progressLabel = 'Checking music library permission…';
    });

    try {
      final allowed = await _scanner.ensurePermission();
      if (!allowed) {
        if (mounted) {
          setState(() {
            _permissionDenied = true;
            _scanning = false;
            _progressLabel = '';
          });
        }
        return;
      }

      setState(() => _progressLabel = 'Reading indexed music…');
      final files = await _scanner.scanSongs();
      if (_cancelRequested) throw const MusicScanCancelled();
      final report = await _cleaner.analyze(
        files,
        audioQuery: _scanner.audioQuery,
        isCancelled: () => _cancelRequested,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() {
            _progress = progress;
            _progressLabel = progress < 0.7
                ? 'Checking files and artwork…'
                : progress < 0.85
                    ? 'Comparing file contents…'
                    : 'Preparing storage report…';
          });
        },
      );
      final now = DateTime.now();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastScanKey, now.toIso8601String());
      if (!mounted) return;
      setState(() {
        _report = report;
        _lastScan = now;
        _scanning = false;
        _progressLabel = 'Scan complete';
      });
    } on MusicScanCancelled {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _progressLabel = 'Scan cancelled';
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _scanError = 'Could not scan music: ${error.message ?? error.code}';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _scanError = 'Could not scan music: $error';
      });
    }
  }

  void _cancelScan() {
    if (!_scanning) return;
    setState(() {
      _cancelRequested = true;
      _progressLabel = 'Cancelling after the current file…';
    });
  }

  Future<Set<int>> _refreshArtwork(
    List<MusicFileInspection> selected,
  ) async {
    final artworkStatus = await _cleaner.refreshArtworkStatus(
      selected.map((inspection) => inspection.file).toList(growable: false),
      audioQuery: _scanner.audioQuery,
    );
    final missing = artworkStatus.entries
        .where((entry) => entry.value == false)
        .map((entry) => entry.key)
        .toSet();
    if (!mounted || _report == null) return missing;
    final refreshed = _report!.inspections.map((inspection) {
      if (!selected.any((item) => item.file.id == inspection.file.id)) {
        return inspection;
      }
      return MusicFileInspection(
        file: inspection.file,
        sizeBytes: inspection.sizeBytes,
        hash: inspection.hash,
        artworkAvailable: inspection.file.albumId == null
            ? false
            : artworkStatus[inspection.file.id],
        issue: inspection.issue,
      );
    }).toList(growable: false);
    setState(() {
      _report = MusicCleanerReport(
        inspections: refreshed,
        duplicateGroups: _report!.duplicateGroups,
        missingArtwork: refreshed
            .where((inspection) => inspection.artworkAvailable == false)
            .toList(growable: false),
        issues: _report!.issues,
        storage: _report!.storage,
      );
    });
    return missing;
  }

  Set<int> get _protectedPlayingIds {
    final player = AudioPlaybackService.instance.handler.player;
    if (!player.playing) return <int>{};
    final tag = player.sequenceState?.currentSource?.tag;
    if (tag is! MediaItem) return <int>{};
    final id = tag.extras?['mediaStoreId'];
    return id is int ? <int>{id} : <int>{};
  }

  Future<void> _deleteDuplicates(
    List<MusicFileInspection> selected,
  ) async {
    final safeFiles = selected
        .where(
          (inspection) =>
              inspection.file.id > 0 &&
              (Uri.tryParse(inspection.file.uri ?? '')?.scheme == 'content') &&
              !_protectedPlayingIds.contains(inspection.file.id),
        )
        .toList(growable: false);
    if (safeFiles.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete selected copies?'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Nothing is deleted automatically. Android will ask you to approve each selected file.',
                ),
                const SizedBox(height: 12),
                for (final inspection in safeFiles) ...[
                  Text(
                    inspection.file.displayName,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    inspection.file.path,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        ),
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
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    var deleted = 0;
    var cancelled = false;
    String? failure;
    for (final inspection in safeFiles) {
      if (_protectedPlayingIds.contains(inspection.file.id)) continue;
      try {
        final success = await MediaActionsService.instance.deleteSong(
          id: inspection.file.id,
          uri: inspection.file.uri,
        );
        if (!success) {
          cancelled = true;
          break;
        }
        await LibraryService.instance.forgetSong(inspection.file.path);
        deleted++;
      } on PlatformException catch (error) {
        failure = error.message ?? error.code;
        break;
      } catch (error) {
        failure = error.toString();
        break;
      }
    }

    if (deleted > 0) {
      await widget.onLibraryChanged();
      if (mounted) await _scan();
    }
    if (!mounted) return;
    final message = failure != null
        ? 'Deleted $deleted file(s). The next deletion failed: $failure'
        : cancelled
            ? 'Deleted $deleted file(s); remaining deletions were cancelled.'
            : 'Deleted $deleted file(s).';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    if (deleted > 0) Navigator.pop(context);
  }

  void _openFileIssues(List<MusicFileIssue> issues) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _MusicCleanerIssueDetails(issues: issues),
      ),
    );
  }

  void _openArtworkDetails(List<MusicFileInspection> files) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _MusicCleanerTrackDetails(
          title: 'Missing album artwork',
          files: files,
          canSelect: true,
          actionLabel: 'Refresh selected artwork status',
          onAction: _refreshArtwork,
          emptyText: 'Every indexed track has accessible album artwork.',
        ),
      ),
    );
  }

  void _openDuplicateDetails(List<DuplicateMusicGroup> groups) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _DuplicateMusicDetails(
          groups: groups,
          protectedIds: _protectedPlayingIds,
          onDelete: _deleteDuplicates,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final report = _report;
    final storage = report?.storage;
    return Scaffold(
      appBar: AppBar(
        title: const EmuBrandTitle(screenTitle: 'Music Cleaner'),
        actions: [
          if (_scanning)
            IconButton(
              tooltip: 'Cancel scan',
              onPressed: _cancelScan,
              icon: const Icon(Icons.close),
            )
          else
            IconButton(
              tooltip: 'Refresh scan',
              onPressed: _scan,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: colors.primary.withValues(alpha: .14),
                        child:
                            Icon(Icons.storage_rounded, color: colors.primary),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Music storage',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              storage == null
                                  ? 'Scan your local music library'
                                  : _formatBytes(storage.totalBytes),
                              style: Theme.of(context)
                                  .textTheme
                                  .headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    storage == null
                        ? 'Storage totals use readable file sizes from Android’s indexed music library.'
                        : '${storage.indexedFiles} indexed files${storage.estimatedBytes ? ' · total is an estimate because some files could not be measured' : ''}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (storage != null) ...[
                    const SizedBox(height: 16),
                    for (final entry
                        in storage.countByFormat.entries.toList()
                          ..sort((a, b) => a.key.compareTo(b.key)))
                      _FormatUsageRow(
                        format: entry.key,
                        count: entry.value,
                        bytes: storage.bytesByFormat[entry.key] ?? 0,
                        totalBytes: storage.totalBytes,
                      ),
                  ],
                ],
              ),
            ),
          ),
          if (_scanning) ...[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(child: Text('Scanning music')),
                        Text('${(_progress * 100).round()}%'),
                      ],
                    ),
                    const SizedBox(height: 10),
                    LinearProgressIndicator(value: _progress),
                    const SizedBox(height: 8),
                    Text(_progressLabel),
                  ],
                ),
              ),
            ),
          ],
          if (_scanError != null)
            _StatusMessage(
              icon: Icons.error_outline,
              color: colors.error,
              text: _scanError!,
            ),
          if (_permissionDenied)
            _StatusMessage(
              icon: Icons.folder_off_outlined,
              color: colors.error,
              text:
                  'Music permission was not granted. Allow audio access in Android settings, then scan again.',
            ),
          const SizedBox(height: 12),
          if (report != null) ...[
            _CleanerCategoryCard(
              icon: Icons.copy_all_outlined,
              title: 'Possible duplicate tracks',
              count: report.duplicateGroups.length,
              subtitle: report.duplicateGroups.isEmpty
                  ? 'No duplicate groups found.'
                  : '${report.duplicateGroups.fold<int>(0, (sum, group) => sum + group.files.length)} candidate copies · ${_formatBytes(report.duplicateGroups.fold<int>(0, (sum, group) => sum + group.estimatedDuplicateBytes))} estimated duplicate storage',
              onTap: () => _openDuplicateDetails(report.duplicateGroups),
            ),
            _CleanerCategoryCard(
              icon: Icons.image_not_supported_outlined,
              title: 'Missing album artwork',
              count: report.missingArtwork.length,
              subtitle: 'Artwork is checked locally; nothing is downloaded.',
              onTap: () => _openArtworkDetails(report.missingArtwork),
            ),
            _CleanerCategoryCard(
              icon: Icons.warning_amber_rounded,
              title: 'File problems',
              count: report.issues.length,
              subtitle:
                  'Missing, inaccessible, empty, unsupported, or unreadable files.',
              onTap: () => _openFileIssues(report.issues),
            ),
            Card(
              child: ListTile(
                leading:
                    Icon(Icons.check_circle_outline, color: colors.primary),
                title: const Text('Scan summary'),
                subtitle: Text(
                  '${report.storage.indexedFiles} files indexed · ${report.duplicateGroups.length} duplicate groups · ${report.missingArtwork.length} without artwork · ${report.issues.length} file issues',
                ),
              ),
            ),
          ] else
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Text(
                  widget.initialFiles.isEmpty
                      ? 'Scan the indexed music library to check storage, duplicate candidates, artwork, and file availability.'
                      : '${widget.initialFiles.length} indexed files are available. Run a scan to analyze them.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          if (_scanError == null && !_permissionDenied)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: FilledButton.icon(
                onPressed: _scanning ? null : _scan,
                icon: Icon(_report == null ? Icons.search : Icons.refresh),
                label: Text(_report == null ? 'Scan music' : 'Scan again'),
              ),
            ),
          if (_lastScan != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Last scan: ${_lastScan!.toLocal()}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}

class _FormatUsageRow extends StatelessWidget {
  const _FormatUsageRow({
    required this.format,
    required this.count,
    required this.bytes,
    required this.totalBytes,
  });

  final String format;
  final int count;
  final int bytes;
  final int totalBytes;

  @override
  Widget build(BuildContext context) {
    final fraction = totalBytes == 0 ? 0.0 : bytes / totalBytes;
    return Padding(
      padding: const EdgeInsets.only(top: 9),
      child: Row(
        children: [
          SizedBox(
            width: 50,
            child: Text(format, style: const TextStyle(fontSize: 12)),
          ),
          Expanded(
            child: LinearProgressIndicator(
              value: fraction.clamp(0, 1),
              minHeight: 6,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$count · ${_formatBytes(bytes)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _CleanerCategoryCard extends StatelessWidget {
  const _CleanerCategoryCard({
    required this.icon,
    required this.title,
    required this.count,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final int count;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: CircleAvatar(
          radius: 16,
          child: Text('$count', style: const TextStyle(fontSize: 12)),
        ),
        onTap: onTap,
      ),
    );
  }
}

class _StatusMessage extends StatelessWidget {
  const _StatusMessage({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(icon, color: color),
            const SizedBox(width: 10),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
  }
}

class _MusicCleanerTrackDetails extends StatefulWidget {
  const _MusicCleanerTrackDetails({
    required this.title,
    required this.files,
    required this.canSelect,
    required this.actionLabel,
    required this.onAction,
    required this.emptyText,
  });

  final String title;
  final List<MusicFileInspection> files;
  final bool canSelect;
  final String actionLabel;
  final Future<Set<int>> Function(List<MusicFileInspection> files) onAction;
  final String emptyText;

  @override
  State<_MusicCleanerTrackDetails> createState() =>
      _MusicCleanerTrackDetailsState();
}

class _MusicCleanerTrackDetailsState extends State<_MusicCleanerTrackDetails> {
  final Set<int> _selected = <int>{};
  bool _refreshing = false;

  Future<void> _runAction() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    final selected = widget.files
        .where((inspection) =>
            _selected.isEmpty || _selected.contains(inspection.file.id))
        .toList(growable: false);
    try {
      final stillMissing = await widget.onAction(selected);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            stillMissing.isEmpty
                ? 'Artwork status refreshed. No selected tracks are missing artwork.'
                : 'Artwork status refreshed for ${selected.length} selected track(s).',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not refresh artwork status: $error')),
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: EmuBrandTitle(screenTitle: widget.title),
      ),
      body: widget.files.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(widget.emptyText, textAlign: TextAlign.center),
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.all(14),
                    itemCount: widget.files.length,
                    itemBuilder: (context, index) {
                      final inspection = widget.files[index];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: widget.canSelect
                              ? Checkbox(
                                  value: _selected.contains(inspection.file.id),
                                  onChanged: (selected) {
                                    setState(() {
                                      if (selected == true) {
                                        _selected.add(inspection.file.id);
                                      } else {
                                        _selected.remove(inspection.file.id);
                                      }
                                    });
                                  },
                                )
                              : const Icon(Icons.music_note_outlined),
                          title: Text(inspection.file.title),
                          subtitle: Text(
                            '${inspection.file.artist.isEmpty ? 'Unknown artist' : inspection.file.artist} · ${inspection.file.album.isEmpty ? 'Unknown album' : inspection.file.album}\n${inspection.file.path}',
                          ),
                          isThreeLine: true,
                        ),
                      );
                    },
                  ),
                ),
                if (widget.canSelect)
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _refreshing ? null : _runAction,
                          icon: _refreshing
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.refresh),
                          label: Text(widget.actionLabel),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _MusicCleanerIssueDetails extends StatelessWidget {
  const _MusicCleanerIssueDetails({required this.issues});

  final List<MusicFileIssue> issues;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const EmuBrandTitle(screenTitle: 'File problems'),
      ),
      body: issues.isEmpty
          ? const Center(
              child: Text(
                  'No unavailable, empty, unsupported, or unreadable files.'),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: issues.length,
              itemBuilder: (context, index) {
                final issue = issues[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: Icon(
                      _issueIcon(issue.type),
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: Text(issue.file.displayName),
                    subtitle: Text(
                      '${_issueLabel(issue.type)} · ${issue.details}\n${issue.file.path}',
                    ),
                    isThreeLine: true,
                  ),
                );
              },
            ),
    );
  }
}

class _DuplicateMusicDetails extends StatefulWidget {
  const _DuplicateMusicDetails({
    required this.groups,
    required this.protectedIds,
    required this.onDelete,
  });

  final List<DuplicateMusicGroup> groups;
  final Set<int> protectedIds;
  final Future<void> Function(List<MusicFileInspection> selected) onDelete;

  @override
  State<_DuplicateMusicDetails> createState() => _DuplicateMusicDetailsState();
}

class _DuplicateMusicDetailsState extends State<_DuplicateMusicDetails> {
  final Set<int> _selected = <int>{};

  @override
  Widget build(BuildContext context) {
    final selectableCount = widget.groups
        .expand((group) => group.files)
        .where((file) =>
            file.file.uri?.startsWith('content://') == true &&
            !widget.protectedIds.contains(file.file.id))
        .length;
    return Scaffold(
      appBar: AppBar(
        title: const EmuBrandTitle(screenTitle: 'Possible duplicate tracks'),
      ),
      body: widget.groups.isEmpty
          ? const Center(child: Text('No duplicate groups found.'))
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      for (final group in widget.groups)
                        Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  group.files.first.file.title,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${group.files.length} copies · ${group.matchReason}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                const SizedBox(height: 8),
                                for (final inspection in group.files)
                                  _duplicateFileTile(inspection),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _selected.isEmpty || selectableCount == 0
                            ? null
                            : () {
                                final selected = widget.groups
                                    .expand((group) => group.files)
                                    .where((inspection) => _selected.contains(
                                          inspection.file.id,
                                        ))
                                    .toList(growable: false);
                                widget.onDelete(selected);
                              },
                        icon: const Icon(Icons.delete_outline),
                        label:
                            Text('Review ${_selected.length} selected file(s)'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _duplicateFileTile(MusicFileInspection inspection) {
    final file = inspection.file;
    final protected = widget.protectedIds.contains(file.id);
    final safe = file.id > 0 && file.uri?.startsWith('content://') == true;
    final selected = _selected.contains(file.id);
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      value: selected,
      onChanged: !safe || protected
          ? null
          : (value) => setState(() {
                if (value == true) {
                  _selected.add(file.id);
                } else {
                  _selected.remove(file.id);
                }
              }),
      title: Text(
        '${file.displayName} · ${_formatBytes(inspection.sizeBytes ?? 0)}',
      ),
      subtitle: Text(
        '${protected ? 'Currently playing — protected' : safe ? 'Select only copies you intend to remove' : 'Cannot safely identify this file; deletion disabled'}\n${file.path}',
      ),
      isThreeLine: true,
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = <String>['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(value >= 10 ? 0 : 1)} ${units[unit]}';
}

IconData _issueIcon(MusicFileIssueType type) => switch (type) {
      MusicFileIssueType.missing => Icons.link_off,
      MusicFileIssueType.unavailable => Icons.folder_off_outlined,
      MusicFileIssueType.zeroBytes => Icons.insert_drive_file_outlined,
      MusicFileIssueType.unsupported => Icons.audiotrack_outlined,
      MusicFileIssueType.unreadable => Icons.broken_image_outlined,
      MusicFileIssueType.validationUnavailable => Icons.help_outline,
    };

String _issueLabel(MusicFileIssueType type) => switch (type) {
      MusicFileIssueType.missing => 'Missing',
      MusicFileIssueType.unavailable => 'Unavailable',
      MusicFileIssueType.zeroBytes => 'Zero-byte file',
      MusicFileIssueType.unsupported => 'Unsupported format',
      MusicFileIssueType.unreadable => 'Invalid or unreadable',
      MusicFileIssueType.validationUnavailable => 'Validation unavailable',
    };
