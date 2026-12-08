import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_config.dart';
import '../widgets/emu_brand_title.dart';
import '../widgets/responsive_layout.dart';

class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog({
    required this.title,
    required this.initialValue,
  });

  final String title;
  final String initialValue;

  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final value = _controller.text.trim();
    if (value.isNotEmpty) Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return AlertDialog(
      backgroundColor: colors.surface,
      title: Text(widget.title, style: TextStyle(color: colors.onSurface)),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 50,
        style: TextStyle(color: colors.onSurface),
        decoration: const InputDecoration(hintText: 'Playlist name'),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen({
    super.key,
    this.librarySongs = const [],
    this.onPlaySong,
    this.initialSongPath,
  });

  final List<Map<String, String>> librarySongs;
  final Future<void> Function(String path)? onPlaySong;
  final String? initialSongPath;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  SupabaseClient get client => Supabase.instance.client;

  List<Map<String, dynamic>> playlists = [];
  List<Map<String, dynamic>> playlistSongs = [];

  Map<String, dynamic>? selectedPlaylist;
  bool loading = true;
  bool busy = false;
  bool initialSongHandled = false;

  String? get userId => supabaseAvailable ? client.auth.currentUser?.id : null;

  Color get bg => Theme.of(context).scaffoldBackgroundColor;
  Color get surface => Theme.of(context).colorScheme.surface;
  Color get accent => Theme.of(context).colorScheme.primary;
  Color get onSurface => Theme.of(context).colorScheme.onSurface;
  Color get muted => Theme.of(context).colorScheme.onSurfaceVariant;

  @override
  void initState() {
    super.initState();
    loadPlaylists();
  }

  void message(String text) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(text), backgroundColor: surface));
  }

  Future<void> loadPlaylists() async {
    if (userId == null) {
      if (mounted) setState(() => loading = false);
      message('Please sign in to manage playlists.');
      return;
    }

    if (mounted) setState(() => loading = true);

    try {
      final data = await client
          .from('playlists')
          .select()
          .eq('user_id', userId!)
          .order('created_at', ascending: false);

      if (!mounted) return;

      setState(() {
        playlists = List<Map<String, dynamic>>.from(data);
      });

      if (widget.initialSongPath != null && !initialSongHandled) {
        initialSongHandled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _choosePlaylistForInitialSong(widget.initialSongPath!);
          }
        });
      }
    } catch (e) {
      message('Could not load playlists: $e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> loadPlaylistSongs(Map<String, dynamic> playlist) async {
    setState(() {
      selectedPlaylist = playlist;
      playlistSongs = [];
      loading = true;
    });

    try {
      final data = await client
          .from('playlist_songs')
          .select()
          .eq('playlist_id', playlist['id'])
          .order('created_at', ascending: true);

      if (!mounted) return;

      setState(() {
        playlistSongs = List<Map<String, dynamic>>.from(data);
      });
    } catch (e) {
      message('Could not load playlist songs: $e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<String?> askPlaylistName({
    String title = 'Create Playlist',
    String initialValue = '',
  }) =>
      showDialog<String>(
        context: context,
        builder: (_) =>
            _PlaylistNameDialog(title: title, initialValue: initialValue),
      );

  Future<void> createPlaylist() async {
    final name = await askPlaylistName();
    if (name == null || name.isEmpty || userId == null) return;

    setState(() => busy = true);

    try {
      await client.from('playlists').insert({'user_id': userId, 'title': name});

      message('Playlist created');
      await loadPlaylists();
    } catch (e) {
      message('Could not create playlist: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> renamePlaylist(Map<String, dynamic> playlist) async {
    if (busy || !mounted) return;

    final oldName = playlist['title']?.toString() ?? '';

    final newName = await askPlaylistName(
      title: 'Rename Playlist',
      initialValue: oldName,
    );

    if (!mounted) return;
    final trimmedName = newName?.trim();
    if (trimmedName == null || trimmedName.isEmpty || trimmedName == oldName) {
      return;
    }

    final currentUserId = userId;
    if (currentUserId == null) {
      message('Please sign in to manage playlists.');
      return;
    }

    setState(() => busy = true);

    try {
      await client
          .from('playlists')
          .update({'title': trimmedName})
          .eq('id', playlist['id'])
          .eq('user_id', currentUserId);

      if (!mounted) return;

      setState(() {
        playlists = playlists
            .map(
              (item) => item['id'] == playlist['id']
                  ? {...item, 'title': trimmedName}
                  : item,
            )
            .toList();
        if (selectedPlaylist?['id'] == playlist['id']) {
          selectedPlaylist = {...selectedPlaylist!, 'title': trimmedName};
        }
      });
      message('Playlist renamed');
    } catch (e) {
      message('Could not rename playlist: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> deletePlaylist(Map<String, dynamic> playlist) async {
    final name = playlist['title']?.toString() ?? 'this playlist';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: surface,
        title: Text('Delete playlist?', style: TextStyle(color: onSurface)),
        content: Text(
          'Delete "$name" and all songs saved inside it?',
          style: TextStyle(color: muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => busy = true);

    try {
      await client
          .from('playlists')
          .delete()
          .eq('id', playlist['id'])
          .eq('user_id', userId!);

      if (selectedPlaylist?['id'] == playlist['id']) {
        setState(() {
          selectedPlaylist = null;
          playlistSongs = [];
        });
      }

      message('Playlist deleted');
      await loadPlaylists();
    } catch (e) {
      message('Could not delete playlist: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> addSongToPlaylist(
    Map<String, dynamic> playlist,
    Map<String, String> song,
  ) async {
    setState(() => busy = true);

    try {
      await client.from('playlist_songs').insert({
        'playlist_id': playlist['id'],
        'song_path': song['path'],
        'title': song['title'],
        'artist': song['artist'] ?? 'Unknown artist',
      });

      message('Added "${song['title']}" to playlist');

      if (selectedPlaylist?['id'] == playlist['id']) {
        await loadPlaylistSongs(playlist);
      }
    } on PostgrestException catch (e) {
      if (e.code == '23505') {
        message('This song is already in this playlist.');
      } else {
        message('Could not add song: ${e.message}');
      }
    } catch (e) {
      message('Could not add song: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> removeSong(Map<String, dynamic> song) async {
    final playlist = selectedPlaylist;
    if (playlist == null) return;

    setState(() => busy = true);

    try {
      await client
          .from('playlist_songs')
          .delete()
          .eq('id', song['id'])
          .eq('playlist_id', playlist['id']);

      message('Song removed from playlist');
      await loadPlaylistSongs(playlist);
    } catch (e) {
      message('Could not remove song: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> chooseSongs(Map<String, dynamic> playlist) async {
    if (widget.librarySongs.isEmpty) {
      message('No local songs found. Scan your music library first.');
      return;
    }

    final existingPaths =
        playlistSongs.map((song) => song['song_path'].toString()).toSet();

    final available = widget.librarySongs
        .where((song) => !existingPaths.contains(song['path']))
        .toList();

    if (available.isEmpty) {
      message('All scanned songs are already in this playlist.');
      return;
    }

    final selected = <String>{};

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final colors = Theme.of(context).colorScheme;

          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(context).size.height * 0.75,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Add songs',
                            style: TextStyle(
                              color: colors.onSurface,
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Text(
                          '${selected.length} selected',
                          style: TextStyle(color: colors.primary),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: available.length,
                      itemBuilder: (_, index) {
                        final song = available[index];
                        final path = song['path']!;
                        final checked = selected.contains(path);

                        return CheckboxListTile(
                          value: checked,
                          activeColor: colors.primary,
                          checkColor: colors.onPrimary,
                          title: Text(
                            song['title'] ?? 'Unknown title',
                            style: TextStyle(color: colors.onSurface),
                          ),
                          subtitle: Text(
                            song['artist'] ?? 'Unknown artist',
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                          onChanged: (value) {
                            setSheetState(() {
                              if (value == true) {
                                selected.add(path);
                              } else {
                                selected.remove(path);
                              }
                            });
                          },
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: selected.isEmpty
                            ? null
                            : () => Navigator.pop(sheetContext),
                        child: const Text('Add selected songs'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (selected.isEmpty) return;

    final songsToAdd =
        available.where((song) => selected.contains(song['path'])).toList();

    for (final song in songsToAdd) {
      await addSongToPlaylist(playlist, song);
    }

    await loadPlaylistSongs(playlist);
  }

  Future<void> _choosePlaylistForInitialSong(String path) async {
    if (playlists.isEmpty) {
      message('Create a playlist first, then add this song.');
      return;
    }

    final song = widget.librarySongs.cast<Map<String, String>?>().firstWhere(
          (item) => item?['path'] == path,
          orElse: () => null,
        );

    if (song == null) return;

    final selectedId = await showModalBottomSheet<dynamic>(
      context: context,
      backgroundColor: surface,
      builder: (sheetContext) {
        final colors = Theme.of(sheetContext).colorScheme;

        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.all(18),
                child: Text(
                  'Add song to playlist',
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ...playlists.map(
                (playlist) => ListTile(
                  leading: Icon(Icons.queue_music, color: colors.primary),
                  title: Text(
                    playlist['title'].toString(),
                    style: TextStyle(color: colors.onSurface),
                  ),
                  onTap: () => Navigator.pop(sheetContext, playlist['id']),
                ),
              ),
            ],
          ),
        );
      },
    );

    if (selectedId == null) return;

    final playlist = playlists.firstWhere((item) => item['id'] == selectedId);

    await addSongToPlaylist(playlist, song);
  }

  Widget playlistTile(Map<String, dynamic> playlist) {
    final colors = Theme.of(context).colorScheme;

    return Card(
      color: colors.surface,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 11),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: ListTile(
        onTap: () => loadPlaylistSongs(playlist),
        leading: CircleAvatar(
          backgroundColor: colors.primaryContainer,
          child: Icon(Icons.queue_music, color: colors.onPrimaryContainer),
        ),
        title: Text(
          playlist['title']?.toString() ?? 'Untitled',
          style: TextStyle(
            color: colors.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Text(
          'Open playlist',
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
        trailing: PopupMenuButton<String>(
          color: colors.surface,
          onSelected: (value) {
            if (value == 'rename') renamePlaylist(playlist);
            if (value == 'delete') deletePlaylist(playlist);
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'rename',
              child: Text('Rename', style: TextStyle(color: colors.onSurface)),
            ),
            const PopupMenuItem(
              value: 'delete',
              child: Text('Delete', style: TextStyle(color: Colors.redAccent)),
            ),
          ],
        ),
      ),
    );
  }

  Widget songTile(Map<String, dynamic> song) {
    final colors = Theme.of(context).colorScheme;
    final path = song['song_path']?.toString() ?? '';

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      leading: CircleAvatar(
        backgroundColor: colors.primaryContainer,
        child: Icon(Icons.music_note, color: colors.onPrimaryContainer),
      ),
      title: Text(
        song['title']?.toString() ?? 'Unknown title',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: colors.onSurface),
      ),
      subtitle: Text(
        song['artist']?.toString() ?? 'Unknown artist',
        maxLines: 1,
        style: TextStyle(color: colors.onSurfaceVariant),
      ),
      onTap: widget.onPlaySong == null ? null : () => widget.onPlaySong!(path),
      trailing: IconButton(
        tooltip: 'Remove song',
        onPressed: () => removeSong(song),
        icon: const Icon(Icons.remove_circle_outline, color: Colors.redAccent),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDetail = selectedPlaylist != null;
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: colors.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: isDetail
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () {
                  setState(() {
                    selectedPlaylist = null;
                    playlistSongs = [];
                  });
                },
              )
            : null,
        title: EmuBrandTitle(
          screenTitle:
              isDetail ? selectedPlaylist!['title'].toString() : 'Playlists',
        ),
        actions: [
          IconButton(
            onPressed: loading
                ? null
                : (isDetail
                    ? () => loadPlaylistSongs(selectedPlaylist!)
                    : loadPlaylists),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: isDetail
          ? FloatingActionButton.extended(
              onPressed: busy ? null : () => chooseSongs(selectedPlaylist!),
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
              icon: const Icon(Icons.playlist_add),
              label: const Text('Add Songs'),
            )
          : FloatingActionButton.extended(
              onPressed: busy ? null : createPlaylist,
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
              icon: const Icon(Icons.add),
              label: const Text('Create Playlist'),
            ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (busy) LinearProgressIndicator(color: colors.primary),
          if (loading)
            Expanded(
              child: Center(
                child: CircularProgressIndicator(color: colors.primary),
              ),
            )
          else if (isDetail)
            Expanded(
              child: playlistSongs.isEmpty
                  ? Center(
                      child: Text(
                        'No songs in this playlist yet.\nTap Add Songs to get started.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          height: 1.6,
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        Padding(
                          padding: responsivePagePadding(
                            context,
                            left: 18,
                            top: 10,
                            right: 18,
                            bottom: 8,
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.music_note, color: colors.primary),
                              const SizedBox(width: 8),
                              Text(
                                '${playlistSongs.length} songs',
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: ListView.builder(
                            itemCount: playlistSongs.length,
                            itemBuilder: (_, index) =>
                                songTile(playlistSongs[index]),
                          ),
                        ),
                      ],
                    ),
            )
          else
            Expanded(
              child: playlists.isEmpty
                  ? Center(
                      child: Text(
                        'No playlists yet.\nCreate your first playlist.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          height: 1.6,
                        ),
                      ),
                    )
                  : ListView(
                      padding: responsivePagePadding(
                        context,
                        left: 16,
                        top: 16,
                        right: 16,
                        bottom: 16,
                      ),
                      children: [
                        Text(
                          'Your collection',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 14),
                        ...playlists.map(playlistTile),
                      ],
                    ),
            ),
        ],
      ),
    );
  }
}
