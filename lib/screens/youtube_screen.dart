import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../services/library_service.dart';
import '../widgets/emu_brand_title.dart';
import '../widgets/responsive_layout.dart';

const String _youtubeApiKey = String.fromEnvironment('YOUTUBE_API_KEY');
const String _youtubeAndroidSha1 = String.fromEnvironment(
  'YOUTUBE_ANDROID_SHA1',
);
const String _youtubeAndroidPackage = 'com.emuplayer.app';

Color _pageBg(BuildContext context) =>
    Theme.of(context).scaffoldBackgroundColor;

Color _surface(BuildContext context) =>
    Theme.of(context).cardTheme.color ?? Theme.of(context).colorScheme.surface;

Color _primaryText(BuildContext context) =>
    Theme.of(context).colorScheme.onSurface;

Color _secondaryText(BuildContext context) =>
    Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

Color _subtleText(BuildContext context) =>
    Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.45);

Color _borderColor(BuildContext context) => Theme.of(context).dividerColor;

Color _accent(BuildContext context) => Theme.of(context).colorScheme.primary;

Color _accentSoft(BuildContext context) =>
    Theme.of(context).colorScheme.primary.withValues(alpha: 0.12);

Map<String, String> _youtubeHeaders() => {
  'X-Android-Package': _youtubeAndroidPackage,
  'X-Android-Cert': _youtubeAndroidSha1
      .replaceAll(':', '')
      .replaceAll(' ', '')
      .toUpperCase(),
};

Future<Map<String, dynamic>> _searchYoutubeApi(
  String query, {
  String? pageToken,
  int maxResults = 20,
  String order = 'relevance',
  String? videoCategoryId,
}) async {
  final params = <String, String>{
    'part': 'snippet',
    'q': query,
    'type': 'video',
    'videoEmbeddable': 'true',
    'maxResults': '$maxResults',
    'regionCode': 'IN',
    'safeSearch': 'moderate',
    'order': order,
    'key': _youtubeApiKey,
  };

  if (videoCategoryId != null) {
    params['videoCategoryId'] = videoCategoryId;
  }

  if (pageToken != null && pageToken.isNotEmpty) {
    params['pageToken'] = pageToken;
  }

  final uri = Uri.https('www.googleapis.com', '/youtube/v3/search', params);

  final response = await http.get(uri, headers: _youtubeHeaders());
  final dynamic body = jsonDecode(response.body);

  if (response.statusCode != 200) {
    final apiError = body is Map ? body['error'] : null;
    final apiStatus = apiError is Map ? apiError['status']?.toString() : null;
    final message =
        response.statusCode == 403 && apiStatus == 'PERMISSION_DENIED'
        ? 'YouTube Data API denied this app build. In Google Cloud, enable '
              'YouTube Data API v3 and allow Android package '
              '$_youtubeAndroidPackage with SHA-1 $_youtubeAndroidSha1 for '
              'this API key.'
        : apiError is Map
        ? (apiError['message']?.toString() ??
              'YouTube search failed (${response.statusCode}).')
        : 'YouTube search failed (${response.statusCode}).';

    throw Exception(message);
  }

  if (body is! Map<String, dynamic>) {
    throw Exception('Invalid response received from YouTube.');
  }

  return body;
}

List<YoutubeVideo> _parseVideos(Map<String, dynamic> body) {
  return (body['items'] as List? ?? const [])
      .whereType<Map<String, dynamic>>()
      .map(YoutubeVideo.fromJson)
      .where((video) => video.id.isNotEmpty)
      .toList();
}

// --------------------------------------------------
// YOUTUBE SEARCH SCREEN
// --------------------------------------------------

class YoutubeSearchScreen extends StatefulWidget {
  const YoutubeSearchScreen({super.key});

  @override
  State<YoutubeSearchScreen> createState() => _YoutubeSearchScreenState();
}

class _YoutubeSearchScreenState extends State<YoutubeSearchScreen> {
  final TextEditingController _searchController = TextEditingController();

  final List<YoutubeVideo> _videos = [];
  final Set<String> _seenSuggestionIds = <String>{};

  bool _loading = false;
  bool _loadingMore = false;
  bool _showingSuggestions = true;
  _YoutubeFeed _selectedFeed = _YoutubeFeed.forYou;
  int _suggestionCycle = 0;
  String _feedCaption = 'Picked for your listening';

  String? _error;
  String? _nextPageToken;

  String _lastQuery = 'Indian music';
  String _lastOrder = 'viewCount';
  String? _lastCategoryId = '10';

  @override
  void initState() {
    super.initState();
    _loadSuggestions();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool get _apiConfigured =>
      _youtubeApiKey.isNotEmpty && _youtubeAndroidSha1.isNotEmpty;

  List<String> _personalizationTerms() {
    try {
      final service = LibraryService.instance;
      final terms = <String>[];
      for (final item in service.recentlyPlayed) {
        final artist = item['artist']?.toString().trim() ?? '';
        if (artist.isNotEmpty &&
            artist.toLowerCase() != 'unknown artist' &&
            !terms.contains(artist)) {
          terms.add(artist);
        }
      }

      if (terms.isEmpty) {
        for (final path in service.favorites) {
          final title = path
              .split(RegExp(r'[/\\]'))
              .last
              .replaceFirst(RegExp(r'\.[^.]+$'), '')
              .replaceAll(RegExp(r'[_-]+'), ' ')
              .trim();
          if (title.length > 2 && !terms.contains(title)) terms.add(title);
          if (terms.length >= 5) break;
        }
      }
      return terms;
    } catch (_) {
      return const <String>[];
    }
  }

  String _suggestionQuery(int cycle, List<String> personalTerms) {
    switch (_selectedFeed) {
      case _YoutubeFeed.forYou:
        if (personalTerms.isEmpty) {
          _feedCaption = 'Popular picks to get you started';
          const starterQueries = <String>[
            'Hindi music mix new songs',
            'Indian indie music discoveries',
            'Punjabi hits music mix',
            'Tamil and Telugu new music',
            'Bollywood acoustic songs',
          ];
          return starterQueries[cycle % starterQueries.length];
        }

        final artist = personalTerms[cycle % personalTerms.length];
        _feedCaption = 'Inspired by $artist and your listening history';
        const recommendationStyles = <String>[
          'similar artists songs',
          'new songs and music videos',
          'best songs playlist',
          'artists like',
          'latest music mix',
        ];
        return '$artist ${recommendationStyles[cycle % recommendationStyles.length]}';

      case _YoutubeFeed.trending:
        _feedCaption = 'Popular music videos in India';
        const trendingQueries = <String>[
          'trending Indian music videos',
          'trending Hindi songs',
          'trending Punjabi music',
          'trending Tamil Telugu songs',
          'viral Indian indie songs',
        ];
        return trendingQueries[cycle % trendingQueries.length];

      case _YoutubeFeed.newReleases:
        _feedCaption = 'Recently published music videos';
        final year = DateTime.now().year;
        const releaseQueries = <String>[
          'new Hindi songs official music video',
          'new Punjabi songs official music video',
          'new Tamil Telugu songs official music video',
          'new Indian indie music video',
          'latest Bollywood songs',
        ];
        return '${releaseQueries[cycle % releaseQueries.length]} $year';
    }
  }

  String _feedTitle() => switch (_selectedFeed) {
    _YoutubeFeed.forYou => 'For You',
    _YoutubeFeed.trending => 'Trending Music',
    _YoutubeFeed.newReleases => 'New Releases',
  };

  Future<void> _loadSuggestions() async {
    if (!_apiConfigured) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error =
            'YouTube setup incomplete. Add YOUTUBE_API_KEY and '
            'YOUTUBE_ANDROID_SHA1 in VS Code launch.json.';
        _videos.clear();
      });

      return;
    }

    final cycle = _suggestionCycle++;
    final query = _suggestionQuery(cycle, _personalizationTerms());
    final order = switch (_selectedFeed) {
      _YoutubeFeed.forYou => 'relevance',
      _YoutubeFeed.trending => 'viewCount',
      _YoutubeFeed.newReleases => 'date',
    };

    setState(() {
      _loading = true;
      _loadingMore = false;
      _showingSuggestions = true;
      _error = null;
      _videos.clear();
      _nextPageToken = null;
      _lastQuery = query;
      _lastOrder = order;
      _lastCategoryId = '10';
    });

    try {
      final body = await _searchYoutubeApi(
        query,
        maxResults: 25,
        order: order,
        videoCategoryId: '10',
      );

      final allResults = _parseVideos(body);
      var results = allResults
          .where((video) => !_seenSuggestionIds.contains(video.id))
          .toList();

      // When YouTube returns only previously seen results, start a new cycle
      // instead of leaving the feed empty.
      if (results.isEmpty) {
        _seenSuggestionIds.clear();
        results = allResults;
      }
      _seenSuggestionIds.addAll(results.map((video) => video.id));
      if (_seenSuggestionIds.length > 250) _seenSuggestionIds.clear();

      if (!mounted) return;

      setState(() {
        _videos.addAll(results);
        _nextPageToken = body['nextPageToken']?.toString();
        _loading = false;
        _error = results.isEmpty
            ? 'No music videos found. Refresh to retry.'
            : null;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _selectFeed(_YoutubeFeed feed) {
    if (_selectedFeed == feed || _loading) return;
    setState(() => _selectedFeed = feed);
    _loadSuggestions();
  }

  Future<void> _search(String rawQuery) async {
    final query = rawQuery.trim();

    if (query.isEmpty) return;

    if (!_apiConfigured) {
      setState(() {
        _error =
            'YouTube setup incomplete. Add YOUTUBE_API_KEY and '
            'YOUTUBE_ANDROID_SHA1 in VS Code launch.json.';
        _videos.clear();
        _nextPageToken = null;
      });

      return;
    }

    setState(() {
      _loading = true;
      _loadingMore = false;
      _showingSuggestions = false;
      _error = null;
      _videos.clear();
      _nextPageToken = null;
      _lastQuery = query;
      _lastOrder = 'relevance';
      _lastCategoryId = null;
    });

    try {
      final body = await _searchYoutubeApi(query);
      final results = _parseVideos(body);

      if (!mounted) return;

      setState(() {
        _videos.addAll(results);
        _nextPageToken = body['nextPageToken']?.toString();
        _loading = false;
        _error = results.isEmpty ? 'No embeddable videos found.' : null;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _loadMore() async {
    final token = _nextPageToken;

    if (token == null || token.isEmpty || _loadingMore || _loading) {
      return;
    }

    setState(() {
      _loadingMore = true;
      _error = null;
    });

    try {
      final body = await _searchYoutubeApi(
        _lastQuery,
        pageToken: token,
        order: _lastOrder,
        videoCategoryId: _lastCategoryId,
      );

      final existing = _videos.map((video) => video.id).toSet();

      final more = _parseVideos(body)
          .where((video) => !existing.contains(video.id))
          .toList();

      if (!mounted) return;

      setState(() {
        _videos.addAll(more);
        _nextPageToken = body['nextPageToken']?.toString();
        _loadingMore = false;

        if (more.isEmpty && _nextPageToken == null) {
          _error = 'No more videos available.';
        }
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loadingMore = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _openVideo(YoutubeVideo video) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => YoutubeVideoScreen(video: video)));
  }

  Widget _videoTile(
    BuildContext context,
    YoutubeVideo video, {
    bool compact = false,
  }) {
    final textColor = _primaryText(context);
    final secondaryColor = _secondaryText(context);

    return Material(
      color: _surface(context),
      borderRadius: BorderRadius.circular(15),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: () => _openVideo(video),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: _borderColor(context)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: compact ? 116 : 136,
                height: compact ? 70 : 82,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.network(
                      video.thumbnail,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => ColoredBox(
                        color: _surface(context),
                        child: Icon(
                          Icons.music_video,
                          color: _accent(context),
                          size: 30,
                        ),
                      ),
                    ),
                    const Center(
                      child: Icon(
                        Icons.play_circle_fill,
                        color: Colors.white,
                        size: 34,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 10, top: 8, bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        video.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: textColor,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        video.channel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: secondaryColor, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Icon(Icons.chevron_right, color: secondaryColor),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textColor = _primaryText(context);
    final secondaryColor = _secondaryText(context);
    final accent = _accent(context);

    return Container(
      color: _pageBg(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: responsivePagePadding(
              context,
              left: 20,
              top: 18,
              right: 16,
              bottom: 14,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'YouTube',
                    style: TextStyle(
                      color: textColor,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh suggestions',
                  onPressed: _loading ? null : _loadSuggestions,
                  icon: Icon(Icons.refresh_rounded, color: accent),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: _accentSoft(context),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: accent.withValues(alpha: 0.2)),
                  ),
                  child: Text(
                    'Official player',
                    style: TextStyle(color: accent, fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: responsivePagePadding(context, left: 18, right: 18),
            child: TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onSubmitted: _search,
              style: TextStyle(color: textColor),
              decoration: InputDecoration(
                hintText: 'Search songs, music videos, artists...',
                hintStyle: TextStyle(color: secondaryColor),
                prefixIcon: Icon(Icons.search, color: accent),
                suffixIcon: IconButton(
                  tooltip: 'Search',
                  onPressed: () => _search(_searchController.text),
                  icon: Icon(Icons.arrow_forward, color: accent),
                ),
                filled: true,
                fillColor: _surface(context),
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(15),
                  borderSide: BorderSide(color: _borderColor(context)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(15),
                  borderSide: BorderSide(color: _borderColor(context)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(15),
                  borderSide: BorderSide(color: accent, width: 1.4),
                ),
              ),
            ),
          ),
          if (_showingSuggestions) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: responsivePagePadding(context, left: 18, right: 18),
                children: [
                  _feedChip(_YoutubeFeed.forYou, Icons.auto_awesome_rounded),
                  const SizedBox(width: 8),
                  _feedChip(_YoutubeFeed.trending, Icons.trending_up_rounded),
                  const SizedBox(width: 8),
                  _feedChip(
                    _YoutubeFeed.newReleases,
                    Icons.new_releases_rounded,
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          Padding(
            padding: responsivePagePadding(context, left: 18, right: 18),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _showingSuggestions ? _feedTitle() : 'Search Results',
                    style: TextStyle(
                      color: textColor,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_showingSuggestions)
            Padding(
              padding: responsivePagePadding(
                context,
                left: 18,
                right: 18,
                top: 4,
              ),
              child: Text(
                _feedCaption,
                style: TextStyle(color: secondaryColor, fontSize: 12),
              ),
            ),
          const SizedBox(height: 12),
          Expanded(
            child: _loading
                ? Center(child: CircularProgressIndicator(color: accent))
                : _videos.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _error == null
                                ? Icons.ondemand_video_rounded
                                : Icons.info_outline,
                            color: accent,
                            size: 48,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _error ?? 'No videos available. Try searching.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: secondaryColor),
                          ),
                          const SizedBox(height: 12),
                          if (_error != null)
                            TextButton(
                              onPressed: _showingSuggestions
                                  ? _loadSuggestions
                                  : () => _search(_searchController.text),
                              child: const Text('Try again'),
                            ),
                        ],
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _showingSuggestions
                        ? _loadSuggestions
                        : () => _search(_searchController.text),
                    child: ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: responsivePagePadding(
                        context,
                        left: 16,
                        top: 0,
                        right: 16,
                        bottom: 20,
                      ),
                      itemCount: _videos.length + 1,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        if (index < _videos.length) {
                          return _videoTile(context, _videos[index]);
                        }

                        if (_nextPageToken == null) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Center(
                              child: Text(
                                _error ?? 'You have reached the end.',
                                style: TextStyle(color: secondaryColor),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          );
                        }

                        return Center(
                          child: _loadingMore
                              ? Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: CircularProgressIndicator(
                                    color: accent,
                                  ),
                                )
                              : OutlinedButton.icon(
                                  onPressed: _loadMore,
                                  icon: const Icon(Icons.expand_more),
                                  label: const Text('Load More Videos'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: accent,
                                    side: BorderSide(color: accent),
                                  ),
                                ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _feedChip(_YoutubeFeed feed, IconData icon) {
    final selected = _selectedFeed == feed;
    final accent = _accent(context);
    return ChoiceChip(
      selected: selected,
      onSelected: _loading ? null : (_) => _selectFeed(feed),
      avatar: Icon(
        icon,
        size: 16,
        color: selected ? Theme.of(context).colorScheme.onPrimary : accent,
      ),
      label: Text(switch (feed) {
        _YoutubeFeed.forYou => 'For You',
        _YoutubeFeed.trending => 'Trending',
        _YoutubeFeed.newReleases => 'New Releases',
      }),
      labelStyle: TextStyle(
        color: selected ? Theme.of(context).colorScheme.onPrimary : accent,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
      selectedColor: accent,
      backgroundColor: _surface(context),
      side: BorderSide(color: accent.withValues(alpha: selected ? 0 : .35)),
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
    );
  }
}

// --------------------------------------------------
// YOUTUBE VIDEO PLAYER SCREEN
// --------------------------------------------------

class YoutubeVideoScreen extends StatefulWidget {
  const YoutubeVideoScreen({super.key, required this.video});

  final YoutubeVideo video;

  @override
  State<YoutubeVideoScreen> createState() => _YoutubeVideoScreenState();
}

class _YoutubeVideoScreenState extends State<YoutubeVideoScreen> {
  late final YoutubePlayerController _controller;
  late YoutubeVideo _currentVideo;

  List<YoutubeVideo> _recommended = [];
  String? _recommendationNextPageToken;

  bool _loadingRecommendations = false;
  bool _loadingMoreRecommendations = false;
  bool _switchingVideo = false;

  String? _recommendationError;
  @override
  void initState() {
    super.initState();

    _currentVideo = widget.video;

    _controller = YoutubePlayerController.fromVideoId(
      videoId: widget.video.id,
      autoPlay: true,
      params: const YoutubePlayerParams(
        showControls: true,
        showFullscreenButton: true,
        strictRelatedVideos: true,
        playsInline: true,
      ),
    );

    _loadRecommendations();
  }

  @override
  void dispose() {
    _controller.close();
    super.dispose();
  }

  Future<void> _loadRecommendations() async {
    if (_youtubeApiKey.isEmpty || _youtubeAndroidSha1.isEmpty) {
      if (!mounted) return;

      setState(() {
        _recommendationError = 'YouTube API setup is incomplete.';
      });

      return;
    }

    setState(() {
      _loadingRecommendations = true;
      _loadingMoreRecommendations = false;
      _recommendationError = null;
      _recommended = [];
      _recommendationNextPageToken = null;
    });

    try {
      final body = await _searchYoutubeApi(
        '${_currentVideo.title} ${_currentVideo.channel}',
        maxResults: 10,
      );

      final videos = _parseVideos(body)
          .where((video) => video.id != _currentVideo.id)
          .toList();

      if (!mounted) return;

      setState(() {
        _recommended = videos;
        _recommendationNextPageToken = body['nextPageToken']?.toString();
        _loadingRecommendations = false;
        _recommendationError = videos.isEmpty
            ? 'No similar videos found.'
            : null;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loadingRecommendations = false;
        _recommendationError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _playVideo(YoutubeVideo video) async {
    if (_switchingVideo || video.id == _currentVideo.id) return;

    setState(() {
      _switchingVideo = true;
      _currentVideo = video;
      _recommended = [];
      _recommendationNextPageToken = null;
    });

    try {
      await _controller.loadVideoById(videoId: video.id);

      if (!mounted) return;

      setState(() => _switchingVideo = false);

      await _loadRecommendations();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _switchingVideo = false;
        _recommendationError =
            'Could not switch video: '
            '${e.toString().replaceFirst('Exception: ', '')}';
      });
    }
  }

  Future<void> _loadMoreRecommendations() async {
    final pageToken = _recommendationNextPageToken;
    if (pageToken == null ||
        pageToken.isEmpty ||
        _loadingRecommendations ||
        _loadingMoreRecommendations) {
      return;
    }

    setState(() {
      _loadingMoreRecommendations = true;
      _recommendationError = null;
    });

    try {
      final body = await _searchYoutubeApi(
        '${_currentVideo.title} ${_currentVideo.channel}',
        maxResults: 10,
        pageToken: pageToken,
      );
      final existingIds = _recommended.map((video) => video.id).toSet()
        ..add(_currentVideo.id);
      final moreVideos = _parseVideos(body)
          .where((video) => !existingIds.contains(video.id))
          .toList();

      if (!mounted) return;
      setState(() {
        _recommended.addAll(moreVideos);
        _recommendationNextPageToken = body['nextPageToken']?.toString();
        _loadingMoreRecommendations = false;
        if (moreVideos.isEmpty && _recommendationNextPageToken == null) {
          _recommendationError = 'No more songs available right now.';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingMoreRecommendations = false;
        _recommendationError = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Widget _recommendedTile(YoutubeVideo video) {
    final textColor = _primaryText(context);
    final secondaryColor = _secondaryText(context);
    final accent = _accent(context);

    return Material(
      color: _surface(context),
      borderRadius: BorderRadius.circular(13),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () => _playVideo(video),
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: _borderColor(context)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 120,
                height: 72,
                child: Image.network(
                  video.thumbnail,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => ColoredBox(
                    color: _surface(context),
                    child: Icon(Icons.music_video, color: accent),
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 4,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        video.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: textColor,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        video.channel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: secondaryColor, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Icon(Icons.play_circle_outline, color: accent, size: 28),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textColor = _primaryText(context);
    final secondaryColor = _secondaryText(context);
    final subtleColor = _subtleText(context);
    final accent = _accent(context);

    return Scaffold(
      backgroundColor: _pageBg(context),
      appBar: AppBar(title: const EmuBrandTitle(screenTitle: 'YouTube Player')),
      body: Column(
        children: [
          YoutubePlayer(controller: _controller, aspectRatio: 16 / 9),
          if (_switchingVideo)
            LinearProgressIndicator(color: accent, minHeight: 2),
          Expanded(
            child: ListView(
              children: [
                Padding(
                  padding: responsivePagePadding(
                    context,
                    left: 18,
                    top: 18,
                    right: 18,
                    bottom: 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _currentVideo.title,
                        style: TextStyle(
                          color: textColor,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _currentVideo.channel,
                        style: TextStyle(color: secondaryColor),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Playback is provided by the official YouTube embedded player. '
                        'YouTube controls, ads and playback restrictions remain in effect.',
                        style: TextStyle(
                          color: subtleColor,
                          fontSize: 12,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 22),
                      Divider(color: _borderColor(context)),
                      const SizedBox(height: 12),
                      Text(
                        'More Videos Like This',
                        style: TextStyle(
                          color: textColor,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_loadingRecommendations)
                        Padding(
                          padding: const EdgeInsets.all(22),
                          child: Center(
                            child: CircularProgressIndicator(color: accent),
                          ),
                        )
                      else if (_recommendationError != null &&
                          _recommended.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Text(
                            _recommendationError!,
                            style: TextStyle(color: secondaryColor),
                          ),
                        )
                      else ...[
                        ..._recommended.map(_recommendedTile),
                        if (_recommendationNextPageToken != null)
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: _loadingMoreRecommendations
                                  ? CircularProgressIndicator(color: accent)
                                  : OutlinedButton.icon(
                                      onPressed: _loadMoreRecommendations,
                                      icon: const Icon(
                                        Icons.expand_more_rounded,
                                      ),
                                      label: const Text('Load More Songs'),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: accent,
                                        side: BorderSide(color: accent),
                                      ),
                                    ),
                            ),
                          )
                        else if (_recommended.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              _recommendationError ?? 'You are all caught up.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: secondaryColor),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------
// YOUTUBE VIDEO MODEL
// --------------------------------------------------

class YoutubeVideo {
  const YoutubeVideo({
    required this.id,
    required this.title,
    required this.channel,
    required this.thumbnail,
  });

  final String id;
  final String title;
  final String channel;
  final String thumbnail;

  factory YoutubeVideo.fromJson(Map<String, dynamic> json) {
    final idData = json['id'] as Map<String, dynamic>? ?? {};
    final snippet = json['snippet'] as Map<String, dynamic>? ?? {};
    final thumbnails = snippet['thumbnails'] as Map<String, dynamic>? ?? {};

    final thumb =
        (thumbnails['high'] ?? thumbnails['medium'] ?? thumbnails['default'])
            as Map<String, dynamic>? ??
        {};

    return YoutubeVideo(
      id: idData['videoId']?.toString() ?? '',
      title: snippet['title']?.toString() ?? 'Untitled video',
      channel: snippet['channelTitle']?.toString() ?? 'YouTube channel',
      thumbnail: thumb['url']?.toString() ?? '',
    );
  }
}

enum _YoutubeFeed { forYou, trending, newReleases }
