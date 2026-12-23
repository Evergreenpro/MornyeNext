import pathlib, re, shutil, sys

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

icons = re.compile(r'\b(?:CupertinoIcons\.(?:backward_fill|forward_fill|pause_fill|play_fill|quote_bubble)|Icons\.(?:skip_previous|skip_next|pause|play_arrow|lyrics_outlined))\b')
for path in ('lib/widgets/player_playback_controls.dart', 'lib/widgets/mini_player.dart',
             'lib/widgets/mornye_player_layout.dart', 'lib/screens/now_playing_screen.dart'):
    f = root / path
    text, count = icons.subn(lambda m: f'enhancerIcon({m[0]})', f.read_text())
    if not count:
        sys.exit(f'{path}: no player icons found')
    # A chosen icon is not a constant
    text = re.sub(r'\bconst ((?:App)?Icon\(\s*enhancerIcon)', r'\1', text)
    f.write_text(imp + text)

edit('lib/widgets/app_icon.dart', "_adaptive && icon != null ?", "_adaptive && icon != null && !enhancerKeeps(icon) ?")
edit('lib/widgets/app_icon.dart', "import 'package:material_ui/material_ui.dart';\n",
     "import 'package:material_ui/material_ui.dart';\n" + imp)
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
print('patched')
