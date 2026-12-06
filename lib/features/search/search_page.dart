import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_state.dart';
import '../../core/settings.dart';
import '../../core/widgets/shimmer_box.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/download_task.dart';
import '../../data/models/track.dart';
import '../../data/models/video_item.dart';
import '../../data/repositories/download_repository.dart';
import '../../data/repositories/music_repository.dart';
import '../../data/repositories/playback_store.dart';
import '../../data/repositories/video_repository.dart';
import '../downloads/download_detail_page.dart';
import '../music/album_detail_page.dart';
import '../music/cover_image.dart';
import '../player/player_service.dart';
import '../video/poster_image.dart';
import '../video/video_detail_page.dart';

/// One search field for the whole library, replacing the per-tab
/// searches that only ever saw one slice.
///
/// The Music tab's search only ever hit the Navidrome repo, the video
/// categories had none, and the download queue could only be eyeballed
/// — so a title you half-remember was three guesses in three places.
/// This page fires one query at music (songs / albums / artists) and
/// video (movies / series / episodes) in parallel and filters the
/// download queue locally, then shows whichever sources answered.
///
/// Results are small list thumbnails, so they carry **no Hero tag**:
/// a flight for a 48px tick adds motion without meaning (the same rule
/// the album/home posters follow, in reverse).
///
/// Sources that cannot answer (no Navidrome / no Emby account) are
/// skipped rather than faked, and the reason is shown as a footnote;
/// a source that fails on a live request keeps the other results
/// visible with a one-line banner instead of blanking the page.
class SearchPage extends StatefulWidget {
  const SearchPage({
    super.key,
    required this.musicRepo,
    required this.videoRepo,
    required this.downloadRepo,
    required this.player,
    required this.history,
    required this.settings,
    this.appState,
  });

  final MusicRepository musicRepo;
  final VideoRepository videoRepo;
  final DownloadRepository downloadRepo;
  final PlayerService player;
  final PlaybackStore history;

  /// Not optional: the search field records its terms into the shared
  /// history, and the video detail page it opens requires the same
  /// service. The shell always owns one.
  final SettingsService settings;
  final AppStateStore? appState;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  /// Long enough to swallow a paste or a burst of typing, short enough
  /// to feel instant. One timer, always restarted while typing.
  static const _debounce = Duration(milliseconds: 300);

  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  Timer? _timer;

  /// The query the visible results belong to (trimmed, non-empty).
  String _query = '';

  /// Guards stale writes: a slow server for an abandoned query must
  /// not overwrite the newer one's results.
  int _runId = 0;

  bool _searching = false;
  bool _searched = false;
  String? _musicError;
  String? _videoError;
  String? _skippedNote;

  List<Track> _songs = const [];
  List<Album> _albums = const [];
  List<Artist> _artists = const [];
  List<VideoItem> _videos = const [];

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onQueryChanged);
    // The whole point of the page is typing: raise the keyboard once
    // the route has its insets.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.removeListener(_onQueryChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onQueryChanged() {
    final q = _controller.text.trim();
    if (q == _query) return;
    _timer?.cancel();
    if (q.isEmpty) {
      setState(_clearResults);
      return;
    }
    setState(() => _searching = true);
    _timer = Timer(_debounce, () => _run(q));
  }

  void _clearResults() {
    _query = '';
    _searching = false;
    _searched = false;
    _musicError = null;
    _videoError = null;
    _skippedNote = null;
    _songs = const [];
    _albums = const [];
    _artists = const [];
    _videos = const [];
  }

  /// Runs one search across every source that has an account.
  ///
  /// Both requests are started before either is awaited, so a slow
  /// music server never holds the video results hostage.
  Future<void> _run(String q) async {
    final id = ++_runId;
    final musicFuture = widget.musicRepo.hasCredentials
        ? _guard(widget.musicRepo.search(q))
        : null;
    final videoFuture = widget.videoRepo.hasCredentials
        ? _guard(widget.videoRepo.search(q))
        : null;
    final music = await musicFuture;
    final video = await videoFuture;
    if (!mounted || id != _runId) return;

    final skipped = <String>[
      if (!widget.musicRepo.hasCredentials) '音乐：还没有 Navidrome 账号',
      if (!widget.videoRepo.hasCredentials) '视频：还没有 Emby 账号',
    ];
    setState(() {
      _query = q;
      _searching = false;
      _searched = true;
      _musicError = music?.error?.toString();
      _videoError = video?.error?.toString();
      _skippedNote = skipped.isEmpty ? null : skipped.join('；');
      final m = music?.value;
      _songs = m?.songs ?? const [];
      _albums = m?.albums ?? const [];
      _artists = m?.artists ?? const [];
      _videos = video?.value ?? const [];
    });
    // History belongs to queries the user actually typed/picked, and
    // only the trimmed term, so padding never lands in the list.
    if (q.isNotEmpty) unawaited(widget.settings.recordSearch(q));
  }

  Future<({T? value, Object? error})?> _guard<T>(Future<T> future) async {
    try {
      return (value: await future, error: null);
    } catch (e) {
      return (value: null, error: e);
    }
  }

  void _submit(String q) {
    final query = q.trim();
    if (query.isEmpty) return;
    _timer?.cancel();
    _controller.text = query;
    _controller.selection = TextSelection.fromPosition(
      TextPosition(offset: query.length),
    );
    _run(query);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 8),
          child: SizedBox(
            height: 44,
            child: TextField(
              controller: _controller,
              focusNode: _focusNode,
              textInputAction: TextInputAction.search,
              onSubmitted: _submit,
              decoration: InputDecoration(
                hintText: '搜索音乐、视频、下载',
                filled: true,
                fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(22),
                  borderSide: BorderSide.none,
                ),
                contentPadding: EdgeInsets.zero,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _controller.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        tooltip: '清空',
                        onPressed: () {
                          _controller.clear();
                          _focusNode.requestFocus();
                        },
                      ),
              ),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          // A re-search keeps the old results on screen with a hairline
          // of progress, instead of flashing a skeleton.
          if (_searching && _searched)
            const ExcludeSemantics(
              excluding: true,
              child: LinearProgressIndicator(minHeight: 2),
            ),
          Expanded(
            child: _query.isEmpty ? _historyView() : _resultsView(),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- empty

  Widget _historyView() {
    final history = widget.settings.searchHistory;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
      children: [
        Text(
          '一次搜索，全部内容',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(
          '音乐（歌曲 / 专辑 / 艺人）、视频（电影 / 剧集 / 单集）和下载队列一起搜。'
          '输入即搜，无需回车。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (history.isNotEmpty) ...[
          const SizedBox(height: 24),
          Row(
            children: [
              Text(
                '最近搜索',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const Spacer(),
              TextButton(
                onPressed: () {
                  widget.settings.clearSearchHistory();
                  setState(() {});
                },
                child: const Text('清空'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final term in history)
                ActionChip(
                  label: Text(term),
                  onPressed: () => _submit(term),
                ),
            ],
          ),
        ],
      ],
    );
  }

  // -------------------------------------------------------------- results

  Widget _resultsView() {
    if (_searching && !_searched) return const _ResultSkeleton();
    final downloads = _downloadResults();
    final empty =
        _songs.isEmpty &&
        _albums.isEmpty &&
        _artists.isEmpty &&
        _videos.isEmpty &&
        downloads.isEmpty;
    if (empty && _musicError == null && _videoError == null) {
      return EmptyView(
        icon: Icons.search_off,
        title: '没有找到“$_query”',
        subtitle: '换个关键词，或者看看服务器里有没有对应的音乐/视频。',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        if (_musicError != null) _sourceError('音乐', _musicError!),
        if (_videoError != null) _sourceError('视频', _videoError!),
        if (_skippedNote != null) _sourceNote(_skippedNote!),
        if (!empty && _musicError == null && _videoError == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '“$_query”的搜索结果',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (_songs.isNotEmpty) ...[
          _sectionHeader('歌曲', _songs.length),
          for (final t in _songs)
            ListTile(
              leading: CoverImage(coverUrl: t.coverUrl, size: 48),
              title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                '${t.artist} · ${t.album}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text(t.durationText),
              onTap: () => widget.player.playTrack(t),
            ),
        ],
        if (_albums.isNotEmpty) ...[
          _sectionHeader('专辑', _albums.length),
          for (final a in _albums)
            ListTile(
              leading: CoverImage(coverUrl: a.coverUrl, size: 48),
              title: Text(a.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                '${a.artist} · ${a.year ?? ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => _openAlbum(a),
            ),
        ],
        if (_artists.isNotEmpty) ...[
          _sectionHeader('艺人', _artists.length),
          for (final a in _artists)
            ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person)),
              title: Text(a.name),
              subtitle: Text('${a.albumCount} 张专辑'),
              // There is no artist page, and inventing one is out of
              // scope here: re-running the query under the artist name
              // is the honest next step ("search the artist").
              onTap: () => _submit(a.name),
            ),
        ],
        if (_videos.isNotEmpty) ...[
          _sectionHeader('视频', _videos.length),
          for (final v in _videos)
            ListTile(
              leading: PosterImage(
                posterUrl: v.posterUrl,
                width: 44,
                height: 62,
                borderRadius: 8,
              ),
              title: Text(v.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                '${v.typeLabel}'
                '${v.year != null ? ' · ${v.year}' : ''}'
                '${v.playbackPositionSeconds > 0 ? ' · 看到 ${v.positionText}' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => _openVideo(v),
            ),
        ],
        if (downloads.isNotEmpty) ...[
          _sectionHeader('下载', downloads.length),
          for (final t in downloads)
            _downloadTile(context, t),
        ],
      ],
    );
  }

  /// Download tasks are client-side state, not a searchable API, so
  /// they are filtered locally against the same query. The repo is a
  /// ChangeNotifier in the app (polling), so a live wrap keeps the
  /// list honest; a snapshot fallback covers non-listening repos.
  List<DownloadTask> _downloadResults() {
    final q = _query.toLowerCase();
    if (q.isEmpty) return const [];
    return widget.downloadRepo.tasks
        .where((t) => t.name.toLowerCase().contains(q))
        .toList();
  }

  Widget _downloadTile(BuildContext context, DownloadTask task) {
    return ListTile(
      leading: const CircleAvatar(child: Icon(Icons.download)),
      title: Text(task.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${task.source.label} · ${task.progressText}'
        '${task.status == DownloadStatus.completed ? ' · 已完成' : ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                DownloadDetailPage(task: task, repo: widget.downloadRepo),
          ),
        );
      },
    );
  }

  Widget _sectionHeader(String title, int count) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: Row(
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(width: 6),
          Text('$count', style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  Widget _sourceError(String label, String error) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 16, color: scheme.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$label 搜索失败：$error',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sourceNote(String note) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Text(note, style: Theme.of(context).textTheme.bodySmall),
    );
  }

  // ----------------------------------------------------------- navigation

  void _openAlbum(Album album) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AlbumDetailPage(
          album: album,
          repo: widget.musicRepo,
          player: widget.player,
          settings: widget.settings,
        ),
      ),
    );
  }

  void _openVideo(VideoItem item) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoDetailPage(
          item: item,
          repo: widget.videoRepo,
          history: widget.history,
          settings: widget.settings,
          appState: widget.appState,
        ),
      ),
    );
  }
}

/// Shimmer rows while the first results come back: same geometry as a
/// result row (48px thumb + two text bars), so the list does not jump
/// when the real rows arrive.
class _ResultSkeleton extends StatelessWidget {
  const _ResultSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      itemCount: 8,
      separatorBuilder: (_, _) => const SizedBox(height: 16),
      itemBuilder: (context, _) {
        return Row(
          children: [
            const SizedBox(
              width: 48,
              height: 48,
              child: ShimmerBox(),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 12,
                    child: ShimmerBox(borderRadius: 6),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 10,
                    width: 140,
                    child: ShimmerBox(borderRadius: 5),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}