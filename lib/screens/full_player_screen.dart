import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../services/library_service.dart';
import '../widgets/emu_brand_title.dart';

class PlayerTrackInfo {
  const PlayerTrackInfo({
    required this.title,
    required this.artist,
    required this.path,
  });

  final String title;
  final String artist;
  final String path;
}

class FullPlayerScreen extends StatefulWidget {
  const FullPlayerScreen({
    super.key,
    required this.player,
    required this.tracks,
    required this.initialIndex,
    required this.artworkBuilder,
    required this.isFavorite,
    required this.onToggleFavorite,
    required this.onVisualizer,
    required this.onEqualizer,
    required this.onTogglePlayback,
    required this.onNext,
    required this.onPrevious,
    required this.onToggleShuffle,
    required this.onCycleRepeat,
  });

  final AudioPlayer player;
  final List<PlayerTrackInfo> tracks;
  final int initialIndex;
  final Widget Function(int index, double size) artworkBuilder;
  final bool Function(String path) isFavorite;
  final Future<void> Function(String path) onToggleFavorite;
  final ValueChanged<int> onVisualizer;
  final VoidCallback onEqualizer;
  final VoidCallback onTogglePlayback;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final Future<void> Function() onToggleShuffle;
  final Future<void> Function() onCycleRepeat;

  @override
  State<FullPlayerScreen> createState() => _FullPlayerScreenState();
}

class _FullPlayerScreenState extends State<FullPlayerScreen> {
  late bool _shuffle = widget.player.shuffleModeEnabled;

  Future<void> _toggleFavorite(String path) async {
    try {
      await widget.onToggleFavorite(path);
      if (mounted) setState(() {});
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update favorite: $error')),
      );
    }
  }

  Future<void> _toggleShuffle() async {
    try {
      await widget.onToggleShuffle();
      if (mounted) setState(() => _shuffle = widget.player.shuffleModeEnabled);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update shuffle: $error')),
      );
    }
  }

  Future<void> _cycleRepeat() async {
    try {
      await widget.onCycleRepeat();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update repeat mode: $error')),
      );
    }
  }

  Future<void> _editLyrics(PlayerTrackInfo track) async {
    try {
      final initialLyrics = LibraryService.instance.lyricsFor(track.path) ?? '';
      final lyrics = await showDialog<String>(
        context: context,
        builder: (_) => _LyricsEditorDialog(initialLyrics: initialLyrics),
      );
      if (lyrics == null) return;
      await LibraryService.instance.saveLyrics(track.path, lyrics);
      if (mounted) setState(() {});
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save lyrics: $error')),
      );
    }
  }

  Future<void> _openQueue() async {
    final sequence = widget.player.sequence ?? const <IndexedAudioSource>[];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFF302D3A),
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * .65,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Up next',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: sequence.isEmpty
                    ? const Center(
                        child: Text(
                          'The playback queue is empty.',
                          style: TextStyle(color: Color(0xFFBDBAC8)),
                        ),
                      )
                    : StreamBuilder<int?>(
                        stream: widget.player.currentIndexStream,
                        initialData: widget.player.currentIndex,
                        builder: (context, snapshot) {
                          final currentIndex = snapshot.data;
                          return ListView.separated(
                            itemCount: sequence.length,
                            separatorBuilder: (_, __) => const Divider(
                              height: 1,
                              indent: 72,
                              color: Color(0xFF45414F),
                            ),
                            itemBuilder: (context, index) {
                              final tag = sequence[index].tag;
                              final item = tag is MediaItem ? tag : null;
                              final fallback = index < widget.tracks.length
                                  ? widget.tracks[index]
                                  : null;
                              final title = item?.title ??
                                  fallback?.title ??
                                  'Unknown track';
                              final artist =
                                  item?.artist ?? fallback?.artist ?? '';
                              final active = currentIndex == index;
                              return ListTile(
                                leading: Icon(
                                  active
                                      ? Icons.equalizer_rounded
                                      : Icons.music_note_rounded,
                                  color: active
                                      ? Colors.white
                                      : const Color(0xFFBDBAC8),
                                ),
                                title: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: active
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                  ),
                                ),
                                subtitle: artist.isEmpty
                                    ? null
                                    : Text(
                                        artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Color(0xFFBDBAC8),
                                        ),
                                      ),
                                onTap: () async {
                                  try {
                                    await widget.player.seek(
                                      Duration.zero,
                                      index: index,
                                    );
                                    if (sheetContext.mounted) {
                                      Navigator.pop(sheetContext);
                                    }
                                  } catch (error) {
                                    if (!sheetContext.mounted) return;
                                    ScaffoldMessenger.of(
                                      sheetContext,
                                    ).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Could not play queue item: $error',
                                        ),
                                      ),
                                    );
                                  }
                                },
                              );
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _lyricsSection(PlayerTrackInfo track) {
    final lyrics = LibraryService.instance.lyricsFor(track.path);
    final hasLyrics = lyrics != null && lyrics.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              'LYRICS',
              style: TextStyle(
                color: Color(0xFFBDBAC8),
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.4,
              ),
            ),
            const Spacer(),
            OutlinedButton(
              onPressed: () => _editLyrics(track),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                minimumSize: const Size(54, 34),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                side: const BorderSide(color: Color(0xFF5A5664)),
                shape: const StadiumBorder(),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(hasLyrics ? 'Edit' : 'Add'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          height: 96,
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF2D2A38),
            borderRadius: BorderRadius.circular(14),
          ),
          alignment: Alignment.center,
          child: hasLyrics
              ? _LyricsDisplay(player: widget.player, lyrics: lyrics)
              : const Text(
                  'No lyrics',
                  style: TextStyle(color: Color(0xFFAAA7B4), fontSize: 14),
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tracks.isEmpty) {
      return const Scaffold(
        backgroundColor: Color(0xFF252231),
        body: SafeArea(
          child: Center(
            child: Text(
              'No track is playing.',
              style: TextStyle(color: Color(0xFFBDBAC8)),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF252231),
      body: SafeArea(
        child: StreamBuilder<int?>(
          stream: widget.player.currentIndexStream,
          initialData: widget.player.currentIndex ?? widget.initialIndex,
          builder: (context, snapshot) {
            final index = (snapshot.data ?? widget.initialIndex)
                .clamp(0, widget.tracks.length - 1);
            final track = widget.tracks[index];
            final screenWidth = MediaQuery.sizeOf(context).width;

            return Column(
              children: [
                SizedBox(
                  height: 54,
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Close player',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: Colors.white,
                          size: 30,
                        ),
                      ),
                      const Expanded(
                        child: Center(
                          child: EmuBrandTitle(
                            screenTitle: 'Now Playing',
                            iconSize: 30,
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'More options',
                        icon: const Icon(
                          Icons.more_vert_rounded,
                          color: Colors.white,
                        ),
                        color: const Color(0xFF302D3A),
                        onSelected: (value) async {
                          switch (value) {
                            case 'shuffle':
                              await _toggleShuffle();
                            case 'visualizer':
                              widget.onVisualizer(index);
                            case 'equalizer':
                              widget.onEqualizer();
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'shuffle',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.shuffle_rounded,
                                  color: _shuffle
                                      ? Colors.white
                                      : const Color(0xFFBDBAC8),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  _shuffle ? 'Shuffle on' : 'Shuffle off',
                                  style: const TextStyle(color: Colors.white),
                                ),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'visualizer',
                            child: Text(
                              'Open visualizer',
                              style: TextStyle(color: Colors.white),
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'equalizer',
                            child: Text(
                              'Equalizer',
                              style: TextStyle(color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(22, 8, 22, 18),
                    child: Column(
                      children: [
                        SizedBox(
                          width: math.min(screenWidth * .84, screenWidth - 44),
                          height: math.min(screenWidth * .84, screenWidth - 44),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x52000000),
                                  blurRadius: 24,
                                  offset: Offset(0, 12),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: widget.artworkBuilder(
                                index,
                                math.min(screenWidth * .84, screenWidth - 44),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    track.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFFBDBAC8),
                                      fontSize: 14,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: widget.isFavorite(track.path)
                                  ? 'Remove from favorites'
                                  : 'Add to favorites',
                              onPressed: () => _toggleFavorite(track.path),
                              icon: Icon(
                                widget.isFavorite(track.path)
                                    ? Icons.star_rounded
                                    : Icons.star_border_rounded,
                                color: widget.isFavorite(track.path)
                                    ? Colors.white
                                    : const Color(0xFFBDBAC8),
                                size: 27,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        _lyricsSection(track),
                      ],
                    ),
                  ),
                ),
                _PlaybackProgress(player: widget.player),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: StreamBuilder<PlayerState>(
                    stream: widget.player.playerStateStream,
                    initialData: widget.player.playerState,
                    builder: (context, playerSnapshot) {
                      final playing =
                          playerSnapshot.data?.playing ?? widget.player.playing;
                      return StreamBuilder<LoopMode>(
                        stream: widget.player.loopModeStream,
                        initialData: widget.player.loopMode,
                        builder: (context, loopSnapshot) {
                          final repeatMode =
                              loopSnapshot.data ?? widget.player.loopMode;
                          return Row(
                            children: [
                              Expanded(
                                child: IconButton(
                                  tooltip: switch (repeatMode) {
                                    LoopMode.one => 'Repeat one',
                                    LoopMode.all => 'Repeat all',
                                    _ => 'Repeat off',
                                  },
                                  onPressed: _cycleRepeat,
                                  icon: Icon(
                                    repeatMode == LoopMode.one
                                        ? Icons.repeat_one_rounded
                                        : Icons.repeat_rounded,
                                    color: repeatMode == LoopMode.off
                                        ? const Color(0xFFBDBAC8)
                                        : Colors.white,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: IconButton(
                                  tooltip: 'Previous track',
                                  onPressed: widget.onPrevious,
                                  icon: const Icon(
                                    Icons.skip_previous_rounded,
                                    color: Colors.white,
                                    size: 34,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 68,
                                height: 68,
                                child: FilledButton(
                                  onPressed: widget.onTogglePlayback,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    foregroundColor: const Color(0xFF252231),
                                    shape: const CircleBorder(),
                                    padding: EdgeInsets.zero,
                                  ),
                                  child: Icon(
                                    playing
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    size: 34,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: IconButton(
                                  tooltip: 'Next track',
                                  onPressed: widget.onNext,
                                  icon: const Icon(
                                    Icons.skip_next_rounded,
                                    color: Colors.white,
                                    size: 34,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: IconButton(
                                  tooltip: 'Playback queue',
                                  onPressed: _openQueue,
                                  icon: const Icon(
                                    Icons.queue_music_rounded,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PlaybackProgress extends StatefulWidget {
  const _PlaybackProgress({required this.player});

  final AudioPlayer player;

  @override
  State<_PlaybackProgress> createState() => _PlaybackProgressState();
}

class _PlaybackProgressState extends State<_PlaybackProgress> {
  bool _seeking = false;
  double _seekValue = 0;

  String _time(Duration value) =>
      '${value.inMinutes}:${value.inSeconds.remainder(60).toString().padLeft(2, '0')}';

  Future<void> _seek(Duration position) async {
    try {
      await widget.player.seek(position);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not seek: $error')),
      );
    } finally {
      if (mounted) setState(() => _seeking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 6),
      child: StreamBuilder<Duration>(
        stream: widget.player.positionStream,
        initialData: widget.player.position,
        builder: (context, snapshot) {
          final duration = widget.player.duration ?? Duration.zero;
          final position = snapshot.data ?? Duration.zero;
          final max = duration.inMilliseconds > 0
              ? duration.inMilliseconds.toDouble()
              : 1.0;
          final value = _seeking
              ? _seekValue.clamp(0.0, max).toDouble()
              : position.inMilliseconds.toDouble().clamp(0.0, max).toDouble();

          return Column(
            children: [
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.5,
                  activeTrackColor: Colors.white,
                  inactiveTrackColor: const Color(0xFF5B5864),
                  thumbColor: Colors.white,
                  overlayColor: Colors.white.withValues(alpha: .12),
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 6),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 14),
                ),
                child: Slider(
                  value: value,
                  max: max,
                  onChangeStart: duration == Duration.zero
                      ? null
                      : (newValue) {
                          setState(() {
                            _seeking = true;
                            _seekValue = newValue;
                          });
                        },
                  onChanged: duration == Duration.zero
                      ? null
                      : (newValue) => setState(() => _seekValue = newValue),
                  onChangeEnd: duration == Duration.zero
                      ? null
                      : (newValue) => _seek(
                            Duration(milliseconds: newValue.round()),
                          ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _time(Duration(milliseconds: value.round())),
                      style: const TextStyle(
                        color: Color(0xFFBDBAC8),
                        fontSize: 11,
                      ),
                    ),
                    Text(
                      _time(duration),
                      style: const TextStyle(
                        color: Color(0xFFBDBAC8),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LyricsDisplay extends StatelessWidget {
  const _LyricsDisplay({
    required this.player,
    required this.lyrics,
  });

  final AudioPlayer player;
  final String lyrics;

  @override
  Widget build(BuildContext context) {
    final timedLyrics = _parseTimedLyrics(lyrics);
    if (timedLyrics.isEmpty) {
      return SingleChildScrollView(
        child: Text(
          lyrics,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xFFE2E0E8),
            height: 1.4,
            fontSize: 13,
          ),
        ),
      );
    }

    return StreamBuilder<Duration>(
      stream: player.positionStream,
      initialData: player.position,
      builder: (context, snapshot) {
        final position = snapshot.data ?? Duration.zero;
        var activeIndex = -1;
        for (var index = 0; index < timedLyrics.length; index++) {
          if (timedLyrics[index].time > position) break;
          activeIndex = index;
        }
        final start = math.max(0, activeIndex - 1);
        final end = math.min(
          timedLyrics.length,
          (activeIndex < 0 ? 0 : activeIndex) + 3,
        );
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var index = start; index < end; index++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  timedLyrics[index].text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: index == activeIndex
                        ? Colors.white
                        : const Color(0xFFAAA7B4),
                    fontSize: index == activeIndex ? 14 : 12,
                    fontWeight: index == activeIndex
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _LyricsEditorDialog extends StatefulWidget {
  const _LyricsEditorDialog({required this.initialLyrics});

  final String initialLyrics;

  @override
  State<_LyricsEditorDialog> createState() => _LyricsEditorDialogState();
}

class _LyricsEditorDialogState extends State<_LyricsEditorDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialLyrics);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final availableHeight =
        screenSize.height - MediaQuery.viewInsetsOf(context).bottom;
    final editorHeight = math.min(
      280.0,
      math.max(100.0, availableHeight - 240),
    );

    return AlertDialog(
      scrollable: true,
      backgroundColor: const Color(0xFF302D3A),
      title: Text(
        _controller.text.trim().isEmpty ? 'Add lyrics' : 'Edit lyrics',
        style: const TextStyle(color: Colors.white),
      ),
      content: SizedBox(
        width: math.min(screenSize.width * .84, 440),
        height: editorHeight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Paste lyrics or timestamped LRC lines such as [00:12.50]...',
              style: TextStyle(color: Color(0xFFBDBAC8), fontSize: 12),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: TextField(
                controller: _controller,
                autofocus: true,
                expands: true,
                minLines: null,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                textAlignVertical: TextAlignVertical.top,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'Enter lyrics',
                  hintStyle: const TextStyle(color: Color(0xFF9996A4)),
                  filled: true,
                  fillColor: const Color(0xFF252231),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _TimedLyric {
  const _TimedLyric(this.time, this.text);

  final Duration time;
  final String text;
}

List<_TimedLyric> _parseTimedLyrics(String lyrics) {
  final timestampPattern = RegExp(r'\[(\d+):(\d{2})(?:[.:](\d{1,3}))?\]');
  final result = <_TimedLyric>[];
  for (final line in lyrics.split('\n')) {
    final timestamps = timestampPattern.allMatches(line).toList();
    if (timestamps.isEmpty) continue;
    final text = line.replaceAll(timestampPattern, '').trim();
    if (text.isEmpty) continue;
    for (final match in timestamps) {
      final minutes = int.tryParse(match.group(1)!);
      final seconds = int.tryParse(match.group(2)!);
      if (minutes == null || seconds == null || seconds > 59) continue;
      final fraction =
          int.tryParse((match.group(3) ?? '').padRight(3, '0')) ?? 0;
      result.add(
        _TimedLyric(
          Duration(
            minutes: minutes,
            seconds: seconds,
            milliseconds: fraction,
          ),
          text,
        ),
      );
    }
  }
  result.sort((first, second) => first.time.compareTo(second.time));
  return result;
}
