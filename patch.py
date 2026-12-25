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
edit('pubspec.yaml', 'liquid_glass_widgets: 1.30.0', 'liquid_glass_widgets: 1.23.0')

edit('android/app/build.gradle.kts', 'applicationId = "com.zarz.mornye"', 'applicationId = "com.evergreenpro.Mornyenext"')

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
version = f'5.5.{500 + run}'
edit('pubspec.yaml', 'version: 5.5.5+183', f'version: {version}+{1000 + run}')
edit('lib/constants/app_info.dart', "version = '5.5.5';", f"version = '{version}';")
edit('lib/constants/app_info.dart', "buildNumber = '183';", f"buildNumber = '{1000 + run}';")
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

# Search inside a playlist
folder = 'lib/screens/library_tracks_folder_screen.dart'
edit(folder, '  Object? _playlistLoadError;\n', "  Object? _playlistLoadError;\n  String _enhancerQuery = '';\n")
edit(folder, '    entries = _orderDraft ?? _sortedEntries(entries, sort);\n', """    entries = _orderDraft ?? _sortedEntries(entries, sort);
    if (_enhancerQuery.isNotEmpty && !_editingOrder) {
      entries = [
        for (final entry in entries)
          if ('${entry.track.name} ${entry.track.artistName} ${entry.track.albumName}'
              .toLowerCase()
              .contains(_enhancerQuery))
            entry,
      ];
    }
""")
edit(folder, '        if (loadingPlaylist)\n', """        if (widget.mode == LibraryTracksFolderMode.playlist && !_editingOrder)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: TextField(
                key: const ValueKey('next-playlist-search'),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search this playlist',
                ),
                onChanged: (value) => setState(
                  () => _enhancerQuery = value.trim().toLowerCase(),
                ),
              ),
            ),
          ),
        if (loadingPlaylist)
""")

# Hide Download on a saved playlist
header = 'lib/widgets/collection_header_actions.dart'
edit(header, 'final VoidCallback onDownloadAll;', 'final VoidCallback? onDownloadAll;')
edit(header, 'final download = HeaderFilledButton(', 'final Widget download = onDownloadAll == null\n        ? const SizedBox.shrink()\n        : HeaderFilledButton(')
playlist = 'lib/screens/playlist_screen.dart'
edit(playlist, '  Widget _buildPage(BuildContext context) {\n', """  String? _checkedTracks;
  bool _allSaved = false;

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

# Playlist rows: fall back to the song file's own artwork
rows = 'lib/screens/library_tracks_folder_screen.dart'
edit(rows, '''child: effectiveCoverUrl != null && effectiveCoverUrl.isNotEmpty
                    ? _buildTrackCover(
                        context,
                        effectiveCoverUrl,
                        size,
                        songFile: inMemoryHistoryItem?.filePath,
                        hasFile: hasFile,
                      )
                    : TrackCoverPlaceholder(size: size),''',
     '''child: _buildTrackCover(
                  context,
                  effectiveCoverUrl ?? '',
                  size,
                  songFile: inMemoryHistoryItem?.filePath,
                  hasFile: true,
                ),''')
edit(rows, '''    return LocalOrNetworkCoverImage(
      url: coverUrl,
      width: size,''', '''    if (coverUrl.isEmpty) {
      return EmbeddedCoverFallback(
        key: ValueKey(entry.track.id),
        songFile: songFile,
        findSongFile: () => firstTrackSongFile(
          [entry.track],
          library: LibraryDatabase.instance,
          history: HistoryDatabase.instance,
        ),
        placeholder: placeholder(),
        builder: (_, preview) => LocalOrNetworkCoverImage(
          url: preview,
          width: size,
          height: size,
          placeholder: (_) => placeholder(),
        ),
      );
    }

    return LocalOrNetworkCoverImage(
      url: coverUrl,
      width: size,''')

print('patched')
