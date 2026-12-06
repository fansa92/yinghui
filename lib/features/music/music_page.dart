import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_state.dart';
import '../../core/models/server.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../core/widgets/desktop_layout.dart';
import '../../core/widgets/server_selector.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/track.dart';
import '../../data/repositories/music_repository.dart';
import '../../data/repositories/server_store.dart';
import '../player/player_service.dart';
import '../servers/servers_page.dart';
import 'album_detail_page.dart';
import 'cover_image.dart';
import 'track_list_page.dart';

/// Music (Navidrome): browse sections, album grid with cover art,
/// search, album detail, favourites. Wired to the real Subsonic API
/// through [MusicRepository]; with no Navidrome credentials it shows an
/// explicit empty state instead of silently presenting demo data.
/// The grid is 2 columns on phones, 4 on desktop (>= 1024 wide).
///
/// Browsing follows Tempus's library layout (layout pattern only):
/// the "浏览" view stacks one section per kind — 专辑, 艺人, 歌单, 收藏 —
/// each with a header and a "查看全部" button that switches to that
/// kind's full list. The filter chips stay as the section navigator.
///
/// A server selector sits at the top: "全部" (all Navidrome servers
/// merged, the default) or one server. The selection is per page and
/// persisted in [AppStateStore]; it only ever filters this page.
class MusicPage extends StatefulWidget {
  const MusicPage({
    super.key,
    required this.repo,
    required this.player,
    required this.store,
    required this.settings,
    this.appState,
  });

  final MusicRepository repo;
  final PlayerService player;
  final ServerStore store;
  final SettingsService settings;

  /// Optional global state: this page's server selection is restored
  /// from it on open and saved back on every change.
  final AppStateStore? appState;

  @override
  State<MusicPage> createState() => _MusicPageState();
}

class _MusicPageState extends State<MusicPage> {
  static const _filters = ['浏览', '专辑', '艺人', '歌单', '收藏'];
  static const _pageSize = 20;

  /// "浏览" stacks every section (Tempus-style); the other filters
  /// show one kind's full list. "浏览" is the default.
  String _filter = '浏览';
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();

  List<Album> _albums = [];
  List<Artist> _artists = [];
  List<Playlist> _playlists = [];
  List<Track> _starredSongs = [];
  List<Album> _starredAlbums = [];

  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  ({List<Track> songs, List<Album> albums, List<Artist> artists})?
  _searchResult;

  /// The store loads asynchronously: when a Navidrome account appears
  /// after this page first built, the list loads instead of staying on
  /// the empty state until the next tab switch.
  bool _hadCredentials = false;

  /// This page's server selection: a server id, or null for "全部".
  /// Restored from [AppStateStore] in initState; [effectiveServerId]
  /// sanitises it against the live server list.
  String? _serverId;

  /// Navidrome server ids seen at the last store change, so a server
  /// added or removed while this page is open updates the selector.
  Set<String> _knownTypeIds = {};

  List<Server> get _typeServers => widget.store.servers
      .where((s) => s.type == ServerType.navidrome)
      .toList();

  /// The selection to actually query: null when nothing is selected
  /// or when the selected server no longer exists (deleted) — the
  /// page then falls back to "全部" instead of querying a ghost.
  String? get _effectiveServerId {
    final id = _serverId;
    if (id == null) return null;
    return _typeServers.any((s) => s.id == id) ? id : null;
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _serverId = widget.appState?.musicServerId;
    _knownTypeIds = _typeServers.map((s) => s.id).toSet();
    _hadCredentials = widget.repo.hasCredentials;
    widget.store.addListener(_onStoreChanged);
    if (_hadCredentials) {
      _loadInitial();
    }
  }

  void _onStoreChanged() {
    final now = widget.repo.hasCredentials;
    if (now &&
        !_hadCredentials &&
        !_loading &&
        _albums.isEmpty &&
        _error == null) {
      _loadInitial();
    }
    _hadCredentials = now;
    // A server added or removed while this page is open must update
    // the selector; a deleted selected server falls back to "全部"
    // and the stale persisted value is cleared.
    final ids = _typeServers.map((s) => s.id).toSet();
    if (ids.length != _knownTypeIds.length || !ids.containsAll(_knownTypeIds)) {
      _knownTypeIds = ids;
      if (_serverId != null && !ids.contains(_serverId)) {
        _serverId = null;
        unawaited(widget.appState?.setMusicServerId(null));
      }
      if (mounted) setState(() {});
    }
  }

  /// Switch this page to one server (or null for "全部") and reload.
  /// The search is cleared: its results belong to the old selection.
  void _selectServer(String? id) {
    if (id == _effectiveServerId) return;
    setState(() {
      _serverId = id;
      _searchResult = null;
      _searchController.clear();
    });
    unawaited(widget.appState?.setMusicServerId(id));
    _loadInitial();
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStoreChanged);
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_filter != '专辑' || _searchResult != null) return;
    if (!_scrollController.hasClients || _loadingMore || !_hasMore) return;
    final max = _scrollController.position.maxScrollExtent;
    if (_scrollController.position.pixels >= max - 400) {
      _loadMoreAlbums();
    }
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final albums = await widget.repo.albums(
        size: _pageSize,
        serverId: _effectiveServerId,
      );
      final artists = await widget.repo.artists(serverId: _effectiveServerId);
      final playlists = await widget.repo.playlists(
        serverId: _effectiveServerId,
      );
      final starred = await widget.repo.starred(serverId: _effectiveServerId);
      if (!mounted) return;
      setState(() {
        _albums = albums;
        _artists = artists;
        _playlists = playlists;
        _starredSongs = starred.songs;
        _starredAlbums = starred.albums;
        _hasMore = albums.length >= _pageSize;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _loadMoreAlbums() async {
    setState(() => _loadingMore = true);
    try {
      final more = await widget.repo.albums(
        size: _pageSize,
        offset: _albums.length,
        serverId: _effectiveServerId,
      );
      if (!mounted) return;
      setState(() {
        _albums = [..._albums, ...more];
        _hasMore = more.length >= _pageSize;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  Future<void> _search(String query) async {
    final q = query.trim();
    if (q.isEmpty) {
      setState(() => _searchResult = null);
      return;
    }
    widget.settings.recordSearch(q);
    setState(() => _loading = true);
    try {
      final result = await widget.repo.search(q, serverId: _effectiveServerId);
      if (!mounted) return;
      setState(() {
        _searchResult = result;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  void _openServers() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => ServersPage(store: widget.store)),
    );
  }

  /// Open an album, forwarding its list [heroTag] so the cover flies
  /// into the detail page and back. Heroes need one unique tag per
  /// route subtree — all tabs live in the shell's subtree — so the
  /// tag is namespaced by the list it came from (see _albumCard).
  void _openAlbum(Album album, {String? heroTag}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AlbumDetailPage(
          album: album,
          repo: widget.repo,
          player: widget.player,
          settings: widget.settings,
          heroTag: heroTag,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.repo.hasCredentials) return _emptyState();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: ServerSelector(
            servers: _typeServers,
            selectedId: _effectiveServerId,
            onSelected: _selectServer,
            onManageServers: _openServers,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextField(
            controller: _searchController,
            decoration: InputDecoration(
              hintText: '搜索歌曲、专辑、艺人',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchController.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _searchController.clear();
                        _search('');
                      },
                    ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: BorderSide.none,
              ),
              filled: true,
              // Theme-aware: the old YingHuiTheme.card (#1A1C22) is a
              // dark box that does not belong in light mode.
              fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
            ),
            textInputAction: TextInputAction.search,
            onSubmitted: _search,
            onChanged: (value) {
              if (value.isEmpty) _search('');
              setState(() {});
            },
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: _filters.map((f) {
              final selected = f == _filter;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(f),
                  selected: selected,
                  onSelected: (_) => setState(() => _filter = f),
                ),
              );
            }).toList(),
          ),
        ),
        Expanded(
          child: _loading && _albums.isEmpty && _searchResult == null
              ? const LoadingView()
              : _error != null
              ? ErrorView(message: '音乐加载失败：\n$_error', onRetry: _loadInitial)
              : _searchResult != null
              ? _searchResults()
              : _filterBody(),
        ),
      ],
    );
  }

  Widget _emptyState() {
    return EmptyView(
      icon: Icons.music_off_outlined,
      title: '还没有 Navidrome 账号',
      subtitle: '在“服务器”里添加 Navidrome 服务器，这里就会显示你的音乐。',
      actionLabel: '去服务器页',
      onAction: _openServers,
    );
  }

  Widget _searchResults() {
    final result = _searchResult!;
    if (result.songs.isEmpty &&
        result.albums.isEmpty &&
        result.artists.isEmpty) {
      return const Center(child: Text('没有找到结果。'));
    }
    return RefreshIndicator(
      // Pull-to-refresh re-runs the current search.
      onRefresh: () => _search(_searchController.text),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          if (result.songs.isNotEmpty) ...[
            const _SectionTitle('歌曲'),
            ...result.songs.map(
              (t) => ListTile(
                leading: CoverImage(coverUrl: t.coverUrl),
                title: Text(t.title),
                subtitle: Text('${t.artist} · ${t.album}'),
                trailing: Text(t.durationText),
                onTap: () => widget.player.playTrack(t),
              ),
            ),
          ],
          if (result.albums.isNotEmpty) ...[
            const _SectionTitle('专辑'),
            ...result.albums.map(
              (a) => ListTile(
                leading: CoverImage(coverUrl: a.coverUrl),
                title: Text(a.title),
                subtitle: Text('${a.artist} · ${a.year ?? ''}'),
                onTap: () => _openAlbum(a),
              ),
            ),
          ],
          if (result.artists.isNotEmpty) ...[
            const _SectionTitle('艺人'),
            ...result.artists.map(
              (a) => ListTile(
                leading: const CircleAvatar(child: Icon(Icons.person)),
                title: Text(a.name),
                subtitle: Text('${a.albumCount} 张专辑'),
              ),
            ),
          ],
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _filterBody() {
    switch (_filter) {
      case '浏览':
        return _browseSections();
      case '艺人':
        if (_artists.isEmpty) {
          return RefreshIndicator(
            onRefresh: _loadInitial,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 120),
                Center(child: Text('还没有艺人。')),
              ],
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: _loadInitial,
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _artists.length,
            itemBuilder: (context, i) {
              final a = _artists[i];
              return ListTile(
                leading: const CircleAvatar(child: Icon(Icons.person)),
                title: Text(a.name),
                subtitle: Text('${a.albumCount} 张专辑 · ${a.sourceLabel}'),
              );
            },
          ),
        );
      case '歌单':
        if (_playlists.isEmpty) {
          return RefreshIndicator(
            onRefresh: _loadInitial,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 120),
                Center(child: Text('还没有歌单。')),
              ],
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: _loadInitial,
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _playlists.length,
            itemBuilder: (context, i) => _playlistTile(_playlists[i]),
          ),
        );
      case '收藏':
        if (_starredSongs.isEmpty && _starredAlbums.isEmpty) {
          return RefreshIndicator(
            onRefresh: _loadInitial,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 120),
                Center(child: Text('还没有收藏。')),
              ],
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: _loadInitial,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              if (_starredAlbums.isNotEmpty) ...[
                const _SectionTitle('收藏的专辑'),
                ..._starredAlbums.map(
                  (a) => ListTile(
                    leading: CoverImage(coverUrl: a.coverUrl),
                    title: Text(a.title),
                    subtitle: Text(a.artist),
                    onTap: () => _openAlbum(a),
                  ),
                ),
              ],
              if (_starredSongs.isNotEmpty) ...[
                const _SectionTitle('收藏的歌曲'),
                ..._starredSongs.map(_starredSongTile),
              ],
              const SizedBox(height: 16),
            ],
          ),
        );
      case '专辑':
      default:
        if (_albums.isEmpty) {
          return RefreshIndicator(
            onRefresh: _loadInitial,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 120),
                Center(child: Text('还没有专辑。')),
              ],
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: _loadInitial,
          child: CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: gridColumnsForWidth(
                      MediaQuery.of(context).size.width,
                    ),
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.85,
                  ),
                  delegate: SliverChildBuilderDelegate((context, i) {
                    // Trailing "loading more" cell. It must only exist
                    // while a page is actually in flight: an
                    // indeterminate CircularProgressIndicator animates
                    // forever, which never lets the tree settle (and
                    // spins on an idle list).
                    if (i >= _albums.length) {
                      return _loadingMore
                          ? const Center(child: CircularProgressIndicator())
                          : const SizedBox.shrink();
                    }
                    final a = _albums[i];
                    return _albumCard(
                      a,
                      'music-albums:${a.serverId}:${a.id}',
                    );
                  }),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 16)),
            ],
          ),
        );
    }
  }

  /// Tempus-style browse view: one section per kind, each with a
  /// header and a "查看全部" button that switches to that kind's
  /// full list. Previews are capped (8 albums, 6 artists, 4
  /// playlists, 4 starred albums/songs) so no section dominates.
  /// Empty sections are hidden; when everything is empty the page
  /// shows a single empty line instead of four.
  Widget _browseSections() {
    final hasAlbums = _albums.isNotEmpty;
    final hasArtists = _artists.isNotEmpty;
    final hasPlaylists = _playlists.isNotEmpty;
    final hasStarred = _starredSongs.isNotEmpty || _starredAlbums.isNotEmpty;
    if (!hasAlbums && !hasArtists && !hasPlaylists && !hasStarred) {
      return RefreshIndicator(
        onRefresh: _loadInitial,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 120),
            Center(child: Text('还没有音乐。')),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadInitial,
      child: CustomScrollView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (hasAlbums) ...[_sectionHeader('专辑', '专辑'), _albumSliverGrid(_albums.take(8).toList(), 'music-browse-album'), _gap(8)],
          if (hasArtists) ...[_sectionHeader('艺人', '艺人'), _artistSliverGrid(_artists.take(6).toList()), _gap(8)],
          if (hasPlaylists) ...[
            _sectionHeader('歌单', '歌单'),
            ..._playlists.take(4).map((p) => _sliverBox(_playlistTile(p))),
          ],
          if (hasStarred) ...[
            _sectionHeader('收藏', '收藏'),
            // The starred albums are a different list from the browse
            // preview above, so the same album can appear in both at
            // once: their hero tags must differ (unique per subtree).
            if (_starredAlbums.isNotEmpty)
              _albumSliverGrid(_starredAlbums.take(4).toList(), 'music-browse-star'),
            ..._starredSongs.take(4).map((t) => _sliverBox(_starredSongTile(t))),
          ],
          _gap(16),
        ],
      ),
    );
  }

  /// A box widget (row, tile, gap) as one sliver of [CustomScrollView].
  ///
  /// The browse view is a sliver scroll view now: its grids are real
  /// [SliverGrid]s instead of shrink-wrapped GridViews inside a
  /// ListView, so only the covers on screen are laid out and decoded.
  Widget _sliverBox(Widget child) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    sliver: SliverToBoxAdapter(child: child),
  );

  Widget _gap(double height) => _sliverBox(SizedBox(height: height));

  /// The album grid as a sliver, with the hero tag namespaced by the
  /// list it belongs to (browse previews, starred, album tab) — Hero
  /// tags must be unique within the shell's single route subtree.
  Widget _albumSliverGrid(List<Album> albums, String tagPrefix) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: gridColumnsForWidth(
            MediaQuery.of(context).size.width,
          ),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.85,
        ),
        delegate: SliverChildBuilderDelegate((context, i) {
          final a = albums[i];
          return _albumCard(a, '$tagPrefix:${a.serverId}:${a.id}');
        }, childCount: albums.length),
      ),
    );
  }

  /// A browse section's header: title on the left, "查看全部" on the
  /// right, switching to that kind's full list (same as its chip).
  Widget _sectionHeader(String title, String filter) {
    return _sliverBox(
      Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Row(
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: () => setState(() => _filter = filter),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('查看全部 ›'),
            ),
          ],
        ),
      ),
    );
  }

  /// One album card: square cover, title, artist · year, source.
  /// Tempus's library grid shows the same three lines under a
  /// square cover.
  ///
  /// [heroTag] namespaces this card's cover within the shell's
  /// single route subtree (all tabs share it); the same tag is
  /// forwarded to [AlbumDetailPage] so the cover flies across.
  Widget _albumCard(Album a, String heroTag) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openAlbum(a, heroTag: heroTag),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SizedBox(
                width: double.infinity,
                child: a.coverUrl == null
                    ? Container(
                        color: YingHuiTheme.primaryGreen.withValues(alpha: 0.2),
                        child: const Center(
                          child: Icon(
                            Icons.album,
                            size: 48,
                            color: YingHuiTheme.primaryGreen,
                          ),
                        ),
                      )
                    : CoverImage(
                        coverUrl: a.coverUrl,
                        fill: true,
                        borderRadius: 0,
                        heroTag: heroTag,
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    a.title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${a.artist} · ${a.year ?? ''}',
                    style: const TextStyle(
                      color: YingHuiTheme.textMuted,
                      fontSize: 13,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    a.sourceLabel,
                    style: const TextStyle(
                      color: YingHuiTheme.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _artistSliverGrid(List<Artist> artists) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: gridColumnsForWidth(
            MediaQuery.of(context).size.width,
          ),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.85,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, i) => _artistCard(artists[i]),
          childCount: artists.length,
        ),
      ),
    );
  }

  /// One artist card: large round avatar, name, album count.
  /// Artists have no cover art in our model (and no detail page),
  /// so the card is display-only, like the artist rows.
  Widget _artistCard(Artist a) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              color: YingHuiTheme.primaryGreen.withValues(alpha: 0.15),
              child: const Center(
                child: CircleAvatar(
                  radius: 40,
                  child: Icon(Icons.person, size: 40),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  a.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '${a.albumCount} 张专辑',
                  style: const TextStyle(
                    color: YingHuiTheme.textMuted,
                    fontSize: 13,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _playlistTile(Playlist p) {
    return ListTile(
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: YingHuiTheme.primaryGreen.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.queue_music, color: YingHuiTheme.primaryGreen),
      ),
      title: Text(p.name),
      subtitle: Text('${p.songCount} 首歌 · ${p.sourceLabel}'),
      onTap: () async {
        final tracks = await widget.repo.playlistTracks(p.id, p.serverId);
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => TrackListPage(
              title: p.name,
              tracks: tracks,
              repo: widget.repo,
              player: widget.player,
            ),
          ),
        );
      },
    );
  }

  Widget _starredSongTile(Track t) {
    return ListTile(
      leading: CoverImage(coverUrl: t.coverUrl),
      title: Text(t.title),
      subtitle: Text('${t.artist} · ${t.album}'),
      trailing: Text(t.durationText),
      onTap: () => widget.player.playTrack(t),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Text(
        text,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
      ),
    );
  }
}
