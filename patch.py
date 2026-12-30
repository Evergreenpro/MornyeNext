import os, pathlib, shutil, sys

# Second mode: let every Icon in Flutter itself be swapped
if sys.argv[1] == '--flutter':
    f = pathlib.Path(sys.argv[2]) / 'packages/flutter/lib/src/widgets/icon.dart'
    text = f.read_text()
    if 'mornyeIconHook' not in text:
        line = 'final IconData? icon = this.icon;'
        if text.count(line) != 1:
            sys.exit('Flutter icon.dart changed')
        text = text.replace(line, 'final IconData? raw = this.icon;\n    final IconData? icon = raw == null ? null : (mornyeIconHook?.call(raw) ?? raw);')
        f.write_text(text + '\nIconData Function(IconData icon)? mornyeIconHook;\n')
    sys.exit()

root = pathlib.Path(sys.argv[1])
here = pathlib.Path(__file__).parent

def edit(path, old, new):
    f = root / path
    text = f.read_text()
    if text.count(old) != 1:
        sys.exit(f'{path}: expected exactly one match for {old!r}')
    f.write_text(text.replace(old, new))

# The glass renderer and shaders that 5.5.1 shipped with
edit('pubspec.yaml', 'liquid_glass_widgets: 1.32.1', 'liquid_glass_widgets: 1.23.0')

edit('android/app/build.gradle.kts', 'applicationId = "com.zarz.mornye"', 'applicationId = "com.evergreenpro.mornyenext"')

shutil.copy(here / 'overlay/lib/enhancer.dart', root / 'lib/enhancer.dart')

tab = 'lib/screens/settings/settings_tab.dart'
edit(tab, "import 'package:mornye/l10n/l10n.dart';\n",
     "import 'package:mornye/enhancer.dart';\nimport 'package:mornye/l10n/l10n.dart';\n")
edit(tab, "  about,\n}", "  enhancer,\n  about,\n}")
edit(tab, "    final about = _Destination(\n", """    final enhancer = _Destination(
      id: _Page.enhancer,
      icon: Icons.tune,
      iconColor: Colors.purple,
      title: 'Mornye NEXT',
      subtitle: 'Extra options',
      keywords: const ['glass', 'navigation'],
      pageBuilder: () => const MornyeEnhancerPage(),
    );
    final about = _Destination(
""")
edit(tab, "[logs, donate, about]", "[enhancer, logs, donate, about]")

bar = 'lib/widgets/mornye_bottom_bar.dart'
edit(bar, "import 'package:mornye/l10n/l10n.dart';\n",
     "import 'package:mornye/enhancer.dart';\nimport 'package:mornye/l10n/l10n.dart';\n")
edit(bar, "    _controller.addListener(_updateTabFold);\n", """    _controller.addListener(_updateTabFold);
    enhancerOriginalGlass.addListener(_onEnhancerChanged);
    loadEnhancer();
""")
edit(bar, "  void _updateTabFold() {", """  void _onEnhancerChanged() {
    if (mounted) setState(() => _player = null);
  }

  void _updateTabFold() {""")
edit(bar, "    _tabFold.dispose();\n",
     "    enhancerOriginalGlass.removeListener(_onEnhancerChanged);\n    _tabFold.dispose();\n")
edit(bar, "final phoneGlassLevel = MornyeGlass.phoneChromeLevel;",
     "final original = enhancerOriginalGlass.value;\n    final phoneGlassLevel = original ? null : MornyeGlass.phoneChromeLevel;")
edit(bar, "final shareGlassPasses =\n        blurEnabled &&",
     "final shareGlassPasses =\n        !original &&\n        blurEnabled &&")
edit(bar, """          onGlassLiftChanged: (lifted) {
            if (mounted && _playerGlassLifted != lifted) {
              setState(() => _playerGlassLifted = lifted);
            }
          },
""", """          onGlassLiftChanged: original
              ? null
              : (lifted) {
                  if (mounted && _playerGlassLifted != lifted) {
                    setState(() => _playerGlassLifted = lifted);
                  }
                },
""")
edit('android/app/src/main/AndroidManifest.xml', 'android:label="Mornye"', 'android:label="Mornye NEXT"')

imp = "import 'package:mornye/enhancer.dart';\n"
edit('lib/main.dart', "import 'package:mornye/app.dart';\n", imp + "import 'package:mornye/app.dart';\n")
edit('lib/main.dart', "      runApp(\n", "      await loadEnhancer();\n      runApp(\n")

def add_import(path, line=imp):
    f = root / path
    f.write_text(line + f.read_text())

edit('lib/services/artist_picture_store.dart',
     "  Future<ArtistPictureRecord?> read(String artist) async =>",
     '''  Future<List<String>> customArtists() async => [
    for (final entry in (await _records).entries)
      if (entry.value.custom != null) entry.key,
  ];

  Future<ArtistPictureRecord?> read(String artist) async =>''')

picture = 'lib/widgets/library_artist_picture.dart'
edit(picture, ".setCustom(artist, path);\n", ".setCustom(artist, path);\n          await enhancerRefreshImages();\n")
edit(picture, ".removeCustom(artist);\n", ".removeCustom(artist);\n          await enhancerRefreshImages();\n")
add_import(picture)

sheet = 'lib/screens/track_metadata_edit_sheet.dart'
edit(sheet, """        await saveReEnrichedMotionArtwork(
          container,
          metadata: {'header_video': artworkUrl},""", """        final cover = _selectedCoverPath;
        if (cover != null) {
          final item = await container
              .read(downloadHistoryProvider.notifier)
              .getByFilePathAsync(widget.filePath);
          final url = item?.coverUrl;
          if (url != null) await enhancerKeepCover(url, cover);
        }
        await saveReEnrichedMotionArtwork(
          container,
          metadata: {'header_video': artworkUrl},""")
add_import(sheet, imp + "import 'package:mornye/providers/download_history_provider.dart';\n")

favorites = root / 'lib/screens/favorite_artists_screen.dart'
old = 'final imageUrl = artist.imageUrl;'
text = favorites.read_text()
if old not in text:
    sys.exit('favorite artists: image not found')
favorites.write_text(imp + text.replace(old, 'final imageUrl = enhancerNoteArtist(artist.name, artist.imageUrl);'))

artist = 'lib/screens/artist_screen.dart'
edit(artist, "  Widget build(BuildContext context) {\n    if (context.isMornye) {\n      return MornyeArtistSurface(",
     """  Widget build(BuildContext context) {
    enhancerNoteArtist(widget.artistName, _headerImageUrl ?? widget.headerImageUrl);
    enhancerNoteArtist(widget.artistName, widget.coverUrl);
    if (context.isMornye) {
      return MornyeArtistSurface(""")
add_import(artist)

search = 'lib/screens/home_tab_search_results.dart'
edit(search, "imageUrl: artistItem.coverUrl,\n", "imageUrl: enhancerNoteArtist(artistItem.name, artistItem.coverUrl),\n")
add_import('lib/screens/home_tab.dart')  # search results is a part of it

edit('lib/main.dart', "      await loadEnhancer();\n", "      await loadEnhancer();\n      unawaited(enhancerRefreshImages());\n")
# Own releases, numbered by build, so the update checker works
run = int(os.environ.get('GITHUB_RUN_NUMBER', '0'))
version = f'5.6.{run}'
edit('pubspec.yaml', 'version: 5.6.0+184', f'version: {version}+{1000 + run}')
edit('lib/constants/app_info.dart', "version = '5.6.0';", f"version = '{version}';")
edit('lib/constants/app_info.dart', "buildNumber = '184';", f"buildNumber = '{1000 + run}';")
updates = 'lib/services/update_checker.dart'
edit(updates, "? AppInfo.githubRepo\n", "? 'evergreenpro/MornyeNext'\n")
edit(updates, 'forceUpdateThreshold = 3;', 'forceUpdateThreshold = 1000000;')

# Custom accent colour
theme = 'lib/theme/mornye_theme.dart'
edit(theme, 'static Color accentColor(MornyeAccent accent, Brightness brightness) {\n',
     'static Color accentColor(MornyeAccent accent, Brightness brightness) {\n    if (enhancerAccent case final custom?) return custom;\n')
add_import(theme)
look = 'lib/screens/settings/appearance_settings_page.dart'
edit(look, 'const _MornyeGlassClaritySlider(),', 'const EnhancerAccentTile(),\n                  const _MornyeGlassClaritySlider(),')
add_import(look)

# The artist page shows your picture, not a four-cover collage
mix = 'lib/screens/library_mix_screen.dart'
edit(mix, 'null => LibraryMixCover(items: _items, size: size),', """null =>
        widget.artist == null
            ? LibraryMixCover(items: _items, size: size)
            : SizedBox.square(
                dimension: size,
                child: LibraryArtistPicture(
                  artist: widget.artist!,
                  cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
                  fallback: (_) => LibraryMixCover(items: _items, size: size),
                ),
              ),""")
edit(mix, 'imageSource: _summary.cover,', """imageSource: widget.artist == null
            ? _summary.cover
            : ref.watch(libraryArtistPictureProvider(widget.artist!)).value?.uri ??
                  _summary.cover,""")
text = (root / mix).read_text()
for line in ("import 'package:mornye/widgets/library_artist_picture.dart';\n",
             "import 'package:mornye/providers/artist_picture_provider.dart';\n"):
    if line not in text:
        add_import(mix, line)

folder = 'lib/screens/library_tracks_folder_screen.dart'

# Hide Download on a saved playlist
header = 'lib/widgets/collection_header_actions.dart'
edit(header, 'final VoidCallback onDownloadAll;', 'final VoidCallback? onDownloadAll;')
edit(header, 'final download = HeaderFilledButton(', 'final Widget download = onDownloadAll == null\n        ? const SizedBox.shrink()\n        : HeaderFilledButton(')
playlist = 'lib/screens/playlist_screen.dart'
edit(playlist, '  Widget _buildPage(BuildContext context) {\n', """  String? _checkedTracks;
  bool _allSaved = true;

  void _checkSaved() {
    final key = _tracks.map((t) => t.id).join(',');
    if (!enhancerHideDownload.value || key == _checkedTracks) return;
    _checkedTracks = key;
    enhancerAllDownloaded(ref, _tracks).then((saved) {
      if (mounted && saved != _allSaved) setState(() => _allSaved = saved);
    });
  }

  Widget _buildPage(BuildContext context) {
    _checkSaved();
""")
edit(playlist, """        onDownloadAll: () => confirmDownloadAllDialog(
          context,""", """        onDownloadAll: enhancerHideDownload.value && _allSaved
            ? null
            : () => confirmDownloadAllDialog(
          context,""")
add_import(playlist)

# Link playlist songs to their files after a scan
scan = 'lib/providers/local_library_provider.dart'
edit(scan, '      completion.complete();\n', '      completion.complete();\n      if (ref.mounted) unawaited(enhancerLinkPlaylists(ref));\n')
add_import(scan)

# Options apply at once
edit(bar, '    enhancerOriginalGlass.addListener(_onEnhancerChanged);\n', '    enhancerOriginalGlass.addListener(_onEnhancerChanged);\n    enhancerRevision.addListener(_onEnhancerChanged);\n')
edit(bar, '    enhancerOriginalGlass.removeListener(_onEnhancerChanged);\n', '    enhancerOriginalGlass.removeListener(_onEnhancerChanged);\n    enhancerRevision.removeListener(_onEnhancerChanged);\n')

# Themer
wrap = 'lib/theme/dynamic_color_wrapper.dart'
edit(wrap, '    // Both styles build below the same _DynamicColorBuilder.', """    enhancerFollowArt(
      ref.watch(currentMediaItemProvider.select((item) => item.value?.artUri)),
    );
    // Both styles build below the same _DynamicColorBuilder.""")
text = (root / wrap).read_text()
start = text.index('        if (themeSettings.style == AppThemeStyle.mornye) {')
end = text.index('  /// Apply AMOLED colors')
body = text[start:end]
body = body.replace('            MornyeTheme.build(\n', '            enhancerTheme(MornyeTheme.build(\n')
body = body.replace('              glassOutlines: themeSettings.mornyeGlassOutlines,\n            ),\n', '              glassOutlines: themeSettings.mornyeGlassOutlines,\n            )),\n')
body = body.replace('              pureBlack: themeSettings.useAmoled,\n            ),\n', '              pureBlack: themeSettings.useAmoled,\n            )),\n')
body = body.replace('return builder(lightTheme, darkTheme, themeSettings.themeMode);', 'return builder(enhancerTheme(lightTheme), enhancerTheme(darkTheme), themeSettings.themeMode);')
(root / wrap).write_text(text[:start] + body + text[end:])
text = (root / wrap).read_text()
if "providers/music_player_provider.dart" not in text:
    add_import(wrap, "import 'package:mornye/providers/music_player_provider.dart';\n")
add_import(wrap)

# Playlist menu: what is not downloaded
edit(folder, '''          networkOfflineTracksAction(context, ref, tracks),
''', '''          networkOfflineTracksAction(context, ref, tracks),
          if (isPlaylistMode)
            ContextMenuAction(
              icon: Icons.download_for_offline_outlined,
              label: _missingIds == null
                  ? 'Show undownloaded songs'
                  : 'Show all songs',
              onSelected: () async {
                if (_missingIds != null) {
                  setState(() => _missingIds = null);
                  return;
                }
                final missing = await enhancerMissing(ref, _folderData.tracks);
                if (mounted) {
                  setState(() => _missingIds = {for (final t in missing) t.id});
                }
              },
            ),
''')

# Hide Download on your own playlists too
add_import(folder)
if "providers/download_history_provider.dart" not in (root / folder).read_text():
    add_import(folder, "import 'package:mornye/providers/download_history_provider.dart';\n")
edit(playlist, "final key = _tracks.map((t) => t.id).join(',');", "final key = '${identityHashCode(ref.read(downloadHistoryProvider))}:${_tracks.map((t) => t.id).join(',')}';")
if "providers/download_history_provider.dart" not in (root / playlist).read_text():
    add_import(playlist, "import 'package:mornye/providers/download_history_provider.dart';\n")

# Add to playlist: songs already there can be added anyway
store = 'lib/providers/library_collections_provider.dart'
edit(store, '  Future<bool> addTrackToPlaylist(String playlistId, Track track) => _mutate(\n', '''  Future<void> addTrackAnyway(String playlistId, Track track) async {
    await ensurePlaylistLoaded(playlistId);
    await _mutate(() async {
      final now = DateTime.now();
      final key = '${trackCollectionKey(track)}#again${now.microsecondsSinceEpoch}';
      await _db.upsertPlaylistTrack(
        playlistId: playlistId,
        trackKey: key,
        trackJson: jsonEncode(track.toJson()),
        addedAt: now.toIso8601String(),
        playlistUpdatedAt: now.toIso8601String(),
      );
      _replacePlaylistById(
        playlistId,
        (current) => current.copyWith(
          tracks: [
            ...current.tracks,
            CollectionTrackEntry(key: key, track: track, addedAt: now),
          ],
          trackKeys: {...current.trackKeys, key},
          updatedAt: now,
        ),
      );
      _invalidatePlaylistPickerSummaries();
    });
  }

  Future<bool> addTrackToPlaylist(String playlistId, Track track) => _mutate(
''')
edit(store, '    _mutationTail = operation.then<void>(\n', '    operation.then<void>((_) => enhancerExportPlaylists(ref)).ignore();\n    _mutationTail = operation.then<void>(\n')
add_import(store)

picker = 'lib/widgets/playlist_picker_sheet.dart'
edit(picker, '''                          enabled: !isAlreadyIn && !_isSubmitting,
                          selected: isSelected,
                          onTap: !isAlreadyIn && !_isSubmitting
                              ? () => _toggle(playlist.id)
                              : null,''', '''                          enabled: !_isSubmitting,
                          selected: isSelected,
                          onTap: _isSubmitting
                              ? null
                              : isAlreadyIn
                              ? () => _addAnyway(playlist)
                              : () => _toggle(playlist.id),''')
edit(picker, '  Future<void> _createPlaylist() async {\n', '''  Future<void> _addAnyway(PlaylistPickerSummary playlist) async {
    final add = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Already added'),
        content: Text('This is already in ${playlist.name}.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Add anyway'),
          ),
        ],
      ),
    );
    if (add != true || !mounted) return;
    final notifier = ref.read(libraryCollectionsProvider.notifier);
    for (final track in widget.tracks) {
      await notifier.addTrackAnyway(playlist.id, track);
    }
    if (!mounted) return;
    showAppSnackBar(
      context,
      content: Text(context.l10n.collectionAddedToPlaylist(playlist.name)),
    );
  }

  Future<void> _createPlaylist() async {
''')

enhancer_call = """    enhancerFollowArt("""
edit(wrap, enhancer_call, """    enhancerStartPlaylistSync(ref);
    enhancerFollowArt(""")

# Original navigation bar: the real 5.5.1 widgets, side by side with the new ones
import urllib.request

classic = ('mornye_bottom_bar', 'mornye_chrome', 'mornye_selection_pill', 'mini_player')
(root / 'lib/classic').mkdir(exist_ok=True)
for name in classic:
    url = f'https://raw.githubusercontent.com/mornyeapp/Mornye/v5.5.1/lib/widgets/{name}.dart'
    code = urllib.request.urlopen(url).read().decode()
    for other in classic:
        code = code.replace(f'package:mornye/widgets/{other}.dart', f'package:mornye/classic/{other}.dart')
    code = code.replace('NowPlayingRoute.growingPage(', 'NowPlayingRoute.growingPage(context: context,')
    # Old bar, always as liquid glass, whatever the phone is rated as
    code = code.replace('ref.watch(mornyeLiquidGlassProvider)', 'true')
    code = code.replace('ref.watch(mornyeGlassLevelProvider)', 'MornyeGlassLevel.liquid')
    code = code.replace('widget.blurEnabled', 'true')
    code = code.replace('onRelease: _onHorizontalRelease,', 'onRelease: (d, t) { _onHorizontalRelease(d, t); return t.abs() >= 48 || (d.primaryVelocity ?? 0).abs() >= 550; },')
    (root / f'lib/classic/{name}.dart').write_text(code)

shell = 'lib/screens/main_shell.dart'
edit(shell, 'builder: (context, _) => MornyeBottomBar(',
     'builder: (context, _) => (enhancerOriginalGlass.value\n                                  ? classic.MornyeBottomBar.new\n                                  : MornyeBottomBar.new)(')
add_import(shell, imp + "import 'package:mornye/classic/mornye_bottom_bar.dart' as classic;\n")

# Export in the order the list is sorted in
edit(folder, '''            onSelected: () => _exportAsM3u8(context, title, _savedEntries),
          ),
''', '''            onSelected: () => _exportAsM3u8(context, title, _savedEntries),
          ),
          ContextMenuAction(
            icon: Icons.sort,
            label: 'Export in current sort order',
            onSelected: () => _exportAsM3u8(
              context,
              title,
              _sortedEntries(
                _savedEntries,
                ref.read(collectionTrackSortsProvider)[_sortKey] ??
                    CollectionTrackSort.custom,
              ),
            ),
          ),
''')

# "Go to artist" with several artists asks which one
edit('lib/controllers/clickable_metadata.dart', '''  if (artistName.trim().isEmpty) {
    _showUnavailable(context, context.l10n.trackArtist);
    return;
  }

''', '''  if (artistName.trim().isEmpty) {
    _showUnavailable(context, context.l10n.trackArtist);
    return;
  }

  if (_buildArtistTapTargets(artistName, artistId).length > 1) {
    await navigateToArtistCredits(
      context,
      artistNames: artistName,
      artistIds: artistId,
      extensionId: extensionId,
    );
    return;
  }

''')

# Search box, undownloaded filter and the Download button's visibility
edit(folder, '  Object? _playlistLoadError;\n', '''  Object? _playlistLoadError;
  String _enhancerQuery = '';
  Set<String>? _missingIds;
  String? _savedKey;
  bool _playlistSaved = true; // hidden until something turns out missing

  void _checkPlaylistSaved(List<Track> tracks) {
    if (!enhancerHideDownload.value) return;
    final key = '${identityHashCode(ref.read(downloadHistoryProvider))}:'
        '${tracks.map((t) => t.id).join(',')}';
    if (key == _savedKey) return;
    _savedKey = key;
    enhancerAllDownloaded(ref, tracks).then((saved) {
      if (mounted && saved != _playlistSaved) {
        setState(() => _playlistSaved = saved);
      }
    });
  }
''')
edit(folder, '    entries = _orderDraft ?? _sortedEntries(entries, sort);\n', '''    entries = _orderDraft ?? _sortedEntries(entries, sort);
    _checkPlaylistSaved([for (final entry in entries) entry.track]);
    if (!_editingOrder && (_enhancerQuery.isNotEmpty || _missingIds != null)) {
      entries = [
        for (final entry in entries)
          if ((_missingIds?.contains(entry.track.id) ?? true) &&
              '${entry.track.name} ${entry.track.artistName} ${entry.track.albumName}'
                  .toLowerCase()
                  .contains(_enhancerQuery))
            entry,
      ];
    }
''')
edit(folder, '        if (loadingPlaylist)\n', '''        if (widget.mode == LibraryTracksFolderMode.playlist && !_editingOrder)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                children: [
                  TextField(
                    key: const ValueKey('next-playlist-search'),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search this playlist',
                    ),
                    onChanged: (value) => setState(
                      () => _enhancerQuery = value.trim().toLowerCase(),
                    ),
                  ),
                  if (_missingIds != null)
                    InputChip(
                      label: const Text('Undownloaded only'),
                      onDeleted: () => setState(() => _missingIds = null),
                    ),
                ],
              ),
            ),
          ),
        if (loadingPlaylist)
''')
# Without Download, Shuffle and Play are the same size, so they sit centred
edit(folder, '''      actions: entries.isEmpty || _editingOrder
          ? null
          : plain
''', '''      actions: entries.isEmpty || _editingOrder
          ? null
          : enhancerHideDownload.value && _playlistSaved
          ? ExpressiveButtonGroup(
              flexible: const {0, 1},
              spacing: 8,
              children: [
                _buildPlayAllCenterButton(_folderData.tracks),
                HeaderFilledButton(
                  key: const ValueKey('collection-shuffle'),
                  icon: Icons.shuffle,
                  label: context.l10n.actionShuffle,
                  tonal: true,
                  onPressed: () => _shuffleAll(_folderData.tracks),
                ),
              ],
            )
          : plain
''')

# Swap Shuffle and Play when Download is showing too
edit(folder, '''                _buildShuffleButton(),
                _buildPlayAllCenterButton(_folderData.tracks),
                _buildDownloadAllCenterButton(_folderData.tracks),
''', '''                _buildPlayAllCenterButton(_folderData.tracks),
                _buildShuffleButton(),
                _buildDownloadAllCenterButton(_folderData.tracks),
''')
edit(folder, '''                _buildDownloadAllCenterButton(_folderData.tracks),
                _buildPlayAllCenterButton(_folderData.tracks),
                _buildShuffleButton(),
''', '''                _buildDownloadAllCenterButton(_folderData.tracks),
                HeaderFilledButton(
                  key: const ValueKey('collection-shuffle'),
                  icon: Icons.shuffle,
                  label: context.l10n.actionShuffle,
                  tonal: true,
                  onPressed: () => _shuffleAll(_folderData.tracks),
                ),
                HeaderCircleButton(
                  icon: Icons.play_arrow_rounded,
                  tooltip: context.l10n.tooltipPlay,
                  tonal: true,
                  onPressed: () => _playAll(_folderData.tracks),
                ),
''')

# Preview controls under the song
edit('lib/providers/preview_player_provider.dart', '  Future<void> pause() async {\n', '''  Future<void> seek(Duration position) async {
    final player = _player;
    if (player == null || !state.isActive) return;
    try {
      await player.seek(position);
      state = state.copyWith(position: position);
    } catch (e) {
      _log.w('Failed to seek preview: $e');
    }
  }

  Future<void> pause() async {
''')

def wrap_row(path, cls, url):
    f = root / path
    text = f.read_text()
    head = '  @override\n  Widget build(BuildContext context, WidgetRef ref) {\n'
    start = text.find(f'class {cls} extends ')
    at = text.find(head, start)
    if start < 0 or at < 0:
        sys.exit(f'{path}: no {cls} row')
    wrapped = ('  @override\n  Widget build(BuildContext context, WidgetRef ref) =>\n'
               f'      EnhancerPreviewRow(url: {url}, child: _row(context, ref));\n\n'
               '  Widget _row(BuildContext context, WidgetRef ref) {\n')
    f.write_text(text[:at] + wrapped + text[at + len(head):])
    if imp not in f.read_text():
        add_import(path)

wrap_row('lib/widgets/track_list_tile.dart', 'TrackListTile', 'track.previewUrl')
wrap_row('lib/widgets/collection_suggestions_section.dart', '_SuggestionRow', 'track.previewUrl')
wrap_row(folder, '_CollectionTrackTile', 'entry.track.previewUrl')

# The home list is a part of home_tab.dart, which holds its imports
home = root / 'lib/screens/home_tab_widgets.dart'
text = home.read_text()
head = '  @override\n  Widget build(BuildContext context, WidgetRef ref) {\n'
at = text.find(head, text.find('class _TrackItemWithStatus extends '))
home.write_text(text[:at] + '''  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      EnhancerPreviewRow(url: track.previewUrl, child: _row(context, ref));

  Widget _row(BuildContext context, WidgetRef ref) {
''' + text[at + len(head):])
if imp not in (root / 'lib/screens/home_tab.dart').read_text():
    add_import('lib/screens/home_tab.dart')

print('patched')
