import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/preview_player_provider.dart';
import 'package:mornye/providers/collection_track_sort_provider.dart';
import 'package:mornye/services/m3u_playlist_service.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart' show mornyeIconHook;
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:mornye/services/artist_picture_store.dart';
import 'package:mornye/services/artist_snapshot_store.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:path_provider/path_provider.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _originalGlassKey = 'enhancer_original_glass';

/// Draws the phone bar the way Mornye 5.5.1 did.
final enhancerOriginalGlass = ValueNotifier<bool>(true);

/// Which set an icon is drawn from. [theme] leaves Mornye's choice.
enum EnhancerIconStyle { theme, material, mornye }

/// name, every glyph it replaces, the Material one, the Mornye one
const _icons = <(String, List<IconData>, IconData, IconData)>[
  ('Play', [Icons.play_arrow, Icons.play_arrow_rounded, CupertinoIcons.play_fill, CupertinoIcons.play_arrow_solid], Icons.play_arrow_rounded, CupertinoIcons.play_fill),
  ('Pause', [Icons.pause, Icons.pause_rounded, CupertinoIcons.pause_fill, CupertinoIcons.pause_solid], Icons.pause_rounded, CupertinoIcons.pause_fill),
  ('Previous', [Icons.skip_previous, Icons.skip_previous_rounded, CupertinoIcons.backward_fill], Icons.skip_previous_rounded, CupertinoIcons.backward_fill),
  ('Next', [Icons.skip_next, Icons.skip_next_rounded, CupertinoIcons.forward_fill], Icons.skip_next_rounded, CupertinoIcons.forward_fill),
  ('Lyrics', [Icons.lyrics, Icons.lyrics_outlined, Icons.lyrics_rounded, CupertinoIcons.quote_bubble, CupertinoIcons.quote_bubble_fill], Icons.lyrics_rounded, CupertinoIcons.quote_bubble),
  ('Queue', [Icons.queue_music, Icons.queue_music_rounded, Icons.queue_music_outlined, CupertinoIcons.list_bullet], Icons.queue_music_rounded, CupertinoIcons.list_bullet),
  ('Shuffle', [Icons.shuffle, Icons.shuffle_rounded, CupertinoIcons.shuffle], Icons.shuffle_rounded, CupertinoIcons.shuffle),
  ('Repeat', [Icons.repeat, Icons.repeat_rounded, CupertinoIcons.repeat], Icons.repeat_rounded, CupertinoIcons.repeat),
  ('Favorite', [Icons.favorite_border, Icons.favorite_border_rounded, CupertinoIcons.heart], Icons.favorite_border_rounded, CupertinoIcons.heart),
  ('Favorited', [Icons.favorite, Icons.favorite_rounded, CupertinoIcons.heart_fill], Icons.favorite_rounded, CupertinoIcons.heart_fill),
  ('More', [Icons.more_horiz, Icons.more_vert, CupertinoIcons.ellipsis], Icons.more_horiz_rounded, CupertinoIcons.ellipsis),
  ('Search', [Icons.search, Icons.search_rounded, CupertinoIcons.search], Icons.search_rounded, CupertinoIcons.search),
  ('Home', [Icons.home, Icons.home_outlined, Icons.home_rounded, CupertinoIcons.house, CupertinoIcons.house_fill], Icons.home_rounded, CupertinoIcons.house_fill),
  ('Library', [Icons.library_music, Icons.library_music_outlined, CupertinoIcons.square_stack, CupertinoIcons.square_stack_fill], Icons.library_music_rounded, CupertinoIcons.square_stack_fill),
  ('Settings', [Icons.settings, Icons.settings_outlined, Icons.settings_rounded, CupertinoIcons.gear, CupertinoIcons.gear_alt_fill], Icons.settings_rounded, CupertinoIcons.gear),
  ('Add', [Icons.add, Icons.add_rounded, CupertinoIcons.add], Icons.add_rounded, CupertinoIcons.add),
  ('Add to playlist', [Icons.playlist_add, CupertinoIcons.text_badge_plus], Icons.playlist_add, CupertinoIcons.text_badge_plus),
  ('Download', [Icons.download, Icons.download_rounded, Icons.download_outlined, CupertinoIcons.arrow_down_circle], Icons.download_rounded, CupertinoIcons.arrow_down_circle),
  ('Share', [Icons.share, Icons.share_outlined, Icons.ios_share, CupertinoIcons.share], Icons.share_rounded, CupertinoIcons.share),
];

final _iconStyles = <String, EnhancerIconStyle>{};
final _replacements = <IconData, IconData>{};

void _rebuildReplacements() {
  _replacements.clear();
  for (final (name, sources, material, mornye) in _icons) {
    final chosen = switch (_iconStyles[name]) {
      EnhancerIconStyle.material => material,
      EnhancerIconStyle.mornye => mornye,
      _ => null,
    };
    if (chosen == null) continue;
    for (final source in sources) {
      _replacements[source] = chosen;
    }
  }
  // Every Icon in the app asks this (see patch.py)
  mornyeIconHook = (icon) => _replacements[icon] ?? icon;
}

/// The person's own Mornye accent; null keeps the preset.
Color? enhancerAccent;

/// Hides "Download" on a playlist that is already saved.
final enhancerHideDownload = ValueNotifier<bool>(false);

Future<void>? _loading;

Future<void> loadEnhancer() =>
    _loading ??= SharedPreferences.getInstance().then((prefs) {
      enhancerOriginalGlass.value = prefs.getBool(_originalGlassKey) ?? true;
      enhancerSameImages.value = prefs.getBool(_sameImagesKey) ?? false;
      for (final (name, _, _, _) in _icons) {
        final saved = prefs.getString('enhancer_icon_$name');
        _iconStyles[name] =
            EnhancerIconStyle.values.asNameMap()[saved] ??
            EnhancerIconStyle.theme;
      }
      _rebuildReplacements();
      final accent = prefs.getInt('enhancer_accent');
      enhancerAccent = accent == null ? null : Color(accent);
      enhancerHideDownload.value =
          prefs.getBool('enhancer_hide_download') ?? false;
      for (final part in _themeParts.keys) {
        final value = prefs.getInt('enhancer_theme_$part');
        if (value != null) _themeColors[part] = Color(value);
      }
      _autoTheme = prefs.getBool('enhancer_theme_auto') ?? false;
      _themeOn = prefs.getBool('enhancer_theme_on') ?? false;
      _autoStyle = prefs.getString('enhancer_theme_auto_style') ?? 'neutral';
      _generateStyle = prefs.getString('enhancer_theme_gen_style') ?? 'neutral';
      final base = prefs.getInt('enhancer_theme_base');
      if (base != null) _baseColor = Color(base);
      _m3uFolder = prefs.getString('enhancer_m3u_folder');
      _m3uOn = prefs.getBool('enhancer_m3u') ?? false;
      _m3uSorted = prefs.getBool('enhancer_m3u_sorted') ?? false;
    });

/// Bumped when an option changes, for widgets that cache what they draw.
final enhancerRevision = ValueNotifier<int>(0);

/// Rebuilds the whole app so a change shows at once.
void enhancerRefresh() {
  enhancerRevision.value++;
  void visit(Element element) {
    element.markNeedsBuild();
    element.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
}

Future<void> _setOriginalGlass(bool value) async {
  enhancerOriginalGlass.value = value;
  enhancerRefresh();
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(_originalGlassKey, value);
}

const _sameImagesKey = 'enhancer_same_images';
const _coversKey = 'enhancer_covers'; // online cover link -> your file
const _artistLinksKey = 'enhancer_artist_links'; // online link -> artist
const _appliedKey = 'enhancer_applied_links';

/// Shows uploaded artist pictures and covers in place of the online ones.
/// Only the cached image changes, so shared and social links are untouched.
final enhancerSameImages = ValueNotifier<bool>(false);

Future<void> _imageWork = Future.value();

Map<String, String> _readMap(SharedPreferences prefs, String key) =>
    (jsonDecode(prefs.getString(key) ?? '{}') as Map).cast<String, String>();

Future<void> enhancerRefreshImages() => _imageWork = _imageWork
    .then((_) => _refreshImages())
    .catchError((Object error) => debugPrint('Mornye NEXT images: $error'));

Future<void> _refreshImages() async {
  await loadEnhancer();
  final prefs = await SharedPreferences.getInstance();
  final wanted = <String, String>{};
  if (enhancerSameImages.value) {
    wanted.addAll(_readMap(prefs, _coversKey));
    final store = ArtistPictureStore.instance;
    final links = _readMap(prefs, _artistLinksKey);
    for (final artist in await store.customArtists()) {
      final path = await store.customPath(artist);
      if (path == null) continue;
      final page = await ArtistSnapshotStore.instance.read(artist);
      for (final url in [
        page?.coverUrl,
        page?.headerImageUrl,
        (await store.read(artist))?.found,
        for (final link in links.entries)
          if (link.value == artist.toLowerCase()) link.key,
      ]) {
        if (url != null && url.startsWith('http')) wanted[url] = path;
      }
    }
  }
  final cache = CoverCacheManager.instance;
  // Forget replaced links first, so switching off brings the originals back
  for (final url in prefs.getStringList(_appliedKey) ?? const <String>[]) {
    if (!wanted.containsKey(url)) await cache.removeFile(url);
  }
  await prefs.setStringList(_appliedKey, wanted.keys.toList());
  for (final MapEntry(key: url, value: path) in wanted.entries) {
    final file = File(path);
    if (!await file.exists()) continue;
    await cache.putFile(
      url,
      await file.readAsBytes(),
      maxAge: const Duration(days: 3650),
      fileExtension: 'jpg',
    );
  }
  PaintingBinding.instance.imageCache.clear();
  PaintingBinding.instance.imageCache.clearLiveImages();
}

/// Remembers that [url] is an online picture of [artist]. Returns [url].
String? enhancerNoteArtist(String artist, String? url) {
  if (url != null && url.startsWith('http')) {
    unawaited(_noteArtist(artist.trim().toLowerCase(), url));
  }
  return url;
}

final _noted = <String>{};

Future<void> _noteArtist(String artist, String url) async {
  if (!_noted.add(url)) return;
  final prefs = await SharedPreferences.getInstance();
  final links = _readMap(prefs, _artistLinksKey);
  if (links[url] == artist) return;
  links[url] = artist;
  await prefs.setString(_artistLinksKey, jsonEncode(links));
  if (await ArtistPictureStore.instance.customPath(artist) != null) {
    await enhancerRefreshImages();
  }
}

/// Keeps the cover you chose for a song whose online cover is [url].
Future<void> enhancerKeepCover(String url, String chosen) async {
  try {
    final folder = Directory(
      '${(await getApplicationSupportDirectory()).path}/enhancer_covers',
    );
    await folder.create(recursive: true);
    final name = sha1.convert(utf8.encode(url));
    final copy = await File(chosen).copy('${folder.path}/$name');
    final prefs = await SharedPreferences.getInstance();
    final covers = _readMap(prefs, _coversKey)..[url] = copy.path;
    await prefs.setString(_coversKey, jsonEncode(covers));
    await enhancerRefreshImages();
  } catch (error) {
    debugPrint('Mornye NEXT cover: $error');
  }
}

Future<void> _setSameImages(bool value) async {
  enhancerSameImages.value = value;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(_sameImagesKey, value);
  await enhancerRefreshImages();
}

/// The panel. Add further enhancements to the list below.
class MornyeEnhancerPage extends StatelessWidget {
  const MornyeEnhancerPage({super.key});

  @override
  Widget build(BuildContext context) {
    loadEnhancer();
    return Scaffold(
      appBar: AppBar(title: const Text('Mornye NEXT')),
      body: ValueListenableBuilder<bool>(
        valueListenable: enhancerOriginalGlass,
        builder: (context, original, _) => ListView(
          children: [
            SettingsSwitchItem(
              title: 'Original navigation bar',
              subtitle: 'Draw the glass bar the 5.5.1 way',
              value: original,
              onChanged: _setOriginalGlass,
            ),
            ValueListenableBuilder<bool>(
              valueListenable: enhancerSameImages,
              builder: (context, same, _) => SettingsSwitchItem(
                title: 'Same artist and cover images',
                subtitle: 'Show your uploads everywhere',
                value: same,
                onChanged: _setSameImages,
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: enhancerHideDownload,
              builder: (context, hide, _) => SettingsSwitchItem(
                title: 'Hide Download on saved playlists',
                subtitle: 'When every song is already on this device',
                value: hide,
                onChanged: (value) async {
                  enhancerHideDownload.value = value;
                  enhancerRefresh();
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('enhancer_hide_download', value);
                },
              ),
            ),
            ListTile(
              title: const Text('Themer'),
              subtitle: const Text('Auto theme from artwork, or your own colours'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const _ThemerPage()),
              ),
            ),
            const _M3uSettings(),
            ListTile(
              title: const Text('Icons'),
              subtitle: const Text('Pick Material or Mornye, icon by icon'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const _IconsPage()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconsPage extends StatefulWidget {
  const _IconsPage();

  @override
  State<_IconsPage> createState() => _IconsPageState();
}

/// Drawn as text, so a preview is never swapped by the choice it shows.
Widget _glyph(BuildContext context, IconData icon) => Text(
  String.fromCharCode(icon.codePoint),
  style: TextStyle(
    fontFamily: icon.fontFamily,
    package: icon.fontPackage,
    fontSize: 26,
    color: Theme.of(context).colorScheme.onSurface,
  ),
);

class _IconsPageState extends State<_IconsPage> {
  Future<void> _choose(String name, EnhancerIconStyle style) async {
    setState(() {
      _iconStyles[name] = style;
      _rebuildReplacements();
    });
    enhancerRefresh();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('enhancer_icon_$name', style.name);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Icons')),
    body: ListView(
      padding: const EdgeInsets.only(bottom: 120),
      children: [
        for (final (name, sources, material, mornye) in _icons)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (style, label, icon) in [
                      (EnhancerIconStyle.theme, 'Theme', sources.first),
                      (EnhancerIconStyle.material, 'Material', material),
                      (EnhancerIconStyle.mornye, 'Mornye', mornye),
                    ])
                      ChoiceChip(
                        avatar: _glyph(context, icon),
                        label: Text(label),
                        showCheckmark: false,
                        selected:
                            (_iconStyles[name] ?? EnhancerIconStyle.theme) ==
                            style,
                        onSelected: (_) => _choose(name, style),
                      ),
                  ],
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// Accent colour picker for Settings > Appearance.
class EnhancerAccentTile extends StatefulWidget {
  const EnhancerAccentTile({super.key});

  @override
  State<EnhancerAccentTile> createState() => _EnhancerAccentTileState();
}

class _EnhancerAccentTileState extends State<EnhancerAccentTile> {
  Future<void> _save(Color? color) async {
    setState(() => enhancerAccent = color);
    enhancerRefresh();
    final prefs = await SharedPreferences.getInstance();
    if (color == null) {
      await prefs.remove('enhancer_accent');
    } else {
      await prefs.setInt('enhancer_accent', color.toARGB32());
    }
  }

  Future<void> _pick() async {
    final color = await enhancerPickColor(
      context,
      enhancerAccent ?? const Color(0xff0071e3),
    );
    if (color != null) await _save(color);
  }

  @override
  Widget build(BuildContext context) => ListTile(
    title: const Text('Custom accent colour'),
    subtitle: const Text('Hold to reset'),
    trailing: CircleAvatar(
      radius: 14,
      backgroundColor: enhancerAccent ?? Colors.grey,
    ),
    onTap: _pick,
    onLongPress: () => _save(null),
  );
}

/// The songs with no file here, found the way playback finds files.
Future<List<Track>> enhancerMissing(WidgetRef ref, List<Track> tracks) async {
  final paths = await ref
      .read(playbackProvider.notifier)
      .resolveTrackFilePaths(tracks);
  return [
    for (var i = 0; i < tracks.length; i++)
      if (paths[i] == null) tracks[i],
  ];
}

Future<bool> enhancerAllDownloaded(WidgetRef ref, List<Track> tracks) async =>
    tracks.isNotEmpty && (await enhancerMissing(ref, tracks)).isEmpty;

/// After a Library scan: records the playlist songs that have a file here.
Future<void> enhancerLinkPlaylists(Ref ref) async {
  try {
    final ids = ref.read(libraryCollectionsProvider).playlists.map((p) => p.id);
    await ref
        .read(libraryCollectionsProvider.notifier)
        .ensurePlaylistsLoaded(ids.toList());
    final history = ref.read(downloadHistoryProvider.notifier);
    final library = ref.read(localLibraryProvider.notifier);
    for (final playlist in ref.read(libraryCollectionsProvider).playlists) {
      for (final entry in playlist.tracks) {
        final track = entry.track;
        if (await history.findByTrackAndArtistAsync(
              track.name,
              track.artistName,
            ) !=
            null) {
          continue;
        }
        final file = await library.findExistingAsync(
          isrc: track.isrc,
          trackName: track.name,
          artistName: track.artistName,
        );
        if (file == null) continue;
        await history.addToHistory(
          DownloadHistoryItem(
            id: 'next-${track.id}',
            trackName: track.name,
            artistName: track.artistName,
            albumName: track.albumName,
            coverUrl: track.coverUrl,
            filePath: file.filePath,
            service: 'Local Library',
            downloadedAt: DateTime.now(),
            isrc: track.isrc,
            spotifyId: track.id,
            duration: track.duration,
          ),
          existingFile: true,
        );
      }
    }
  } catch (error) {
    debugPrint('Mornye NEXT playlists: $error');
  }
}

// ---------------------------------------------------------------- Themer

const _themeParts = <String, String>{
  'background': 'Background',
  'background_highlight': 'Background highlight',
  'surface': 'Cards and sheets',
  'surface_highlight': 'Raised cards and menus',
  'surface_press': 'Pressed cards',
  'text': 'Text',
  'text_subdued': 'Secondary text',
  'accent': 'Accent',
  'on_accent': 'Text on accent',
  'accent_highlight': 'Second accent',
  'tinted': 'Tinted buttons and chips',
  'decorative': 'Lines and borders',
  'decorative_subdued': 'Faint dividers',
  'announcement': 'Highlights',
  'negative': 'Errors and delete',
  'scrim': 'Dimming behind sheets',
};
const _styles = ['light', 'neutral', 'dark'];
final _themeColors = <String, Color>{};
bool _themeOn = false;
bool _autoTheme = false;
String _autoStyle = 'neutral';
String _generateStyle = 'neutral';
Color _baseColor = const Color(0xff0077b6);
Uri? _autoArt;
var _autoColors = <String, Color>{};

/// A whole palette from one colour.
Map<String, Color> _palette(Color seed, String style) {
  final c = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: style == 'light' ? Brightness.light : Brightness.dark,
    dynamicSchemeVariant: style == 'neutral'
        ? DynamicSchemeVariant.fidelity
        : DynamicSchemeVariant.tonalSpot,
  );
  return {
    'background': c.surface,
    'background_highlight': c.surfaceContainerLow,
    'surface': c.surfaceContainer,
    'surface_highlight': c.surfaceContainerHigh,
    'surface_press': c.surfaceContainerHighest,
    'text': c.onSurface,
    'text_subdued': c.onSurfaceVariant,
    'accent': c.primary,
    'on_accent': c.onPrimary,
    'accent_highlight': c.secondary,
    'tinted': c.secondaryContainer,
    'decorative': c.outline,
    'decorative_subdued': c.outlineVariant,
    'announcement': c.tertiary,
    'negative': c.error,
    'scrim': c.scrim,
  };
}

/// Lays your colours, or the artwork's, over the app's theme.
ThemeData enhancerTheme(ThemeData base) {
  final colors = <String, Color>{
    if (enhancerAccent != null) 'accent': enhancerAccent!,
    if (_themeOn) ..._themeColors,
    if (_themeOn && _autoTheme) ..._autoColors,
  };
  if (colors.isEmpty) return base;
  final background = colors['background'];
  final surface = colors['surface'];
  final text = colors['text'];
  final accent = colors['accent'];
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(
      primary: accent,
      onPrimary: colors['on_accent'],
      secondary: colors['accent_highlight'],
      secondaryContainer: colors['tinted'],
      tertiary: colors['announcement'],
      error: colors['negative'],
      surface: background,
      onSurface: text,
      onSurfaceVariant: colors['text_subdued'],
      surfaceContainerLowest: background,
      surfaceContainerLow: colors['background_highlight'],
      surfaceContainer: surface,
      surfaceContainerHigh: colors['surface_highlight'],
      surfaceContainerHighest: colors['surface_press'],
      outline: colors['decorative'],
      outlineVariant: colors['decorative_subdued'],
      scrim: colors['scrim'],
    ),
    primaryColor: accent,
    scaffoldBackgroundColor: background,
    canvasColor: background,
    cardColor: surface,
    dividerColor: colors['decorative_subdued'],
    textTheme: text == null
        ? null
        : base.textTheme.apply(bodyColor: text, displayColor: text),
  );
}

/// Called with the artwork of what is playing.
void enhancerFollowArt(Uri? art) {
  if (!_themeOn || !_autoTheme || art == null || art == _autoArt) return;
  _autoArt = art;
  unawaited(_readArt(art));
}

Future<void> _readArt(Uri art) async {
  try {
    final ImageProvider image = art.scheme.startsWith('http')
        ? CachedNetworkImageProvider(
            art.toString(),
            cacheManager: CoverCacheManager.instance,
          )
        : FileImage(File.fromUri(art));
    final scheme = await ColorScheme.fromImageProvider(provider: image);
    if (art != _autoArt) return;
    _autoColors = _palette(scheme.primary, _autoStyle);
    enhancerRefresh();
  } catch (error) {
    debugPrint('Mornye NEXT theme: $error');
  }
}

class _ThemerPage extends ConsumerStatefulWidget {
  const _ThemerPage();

  @override
  ConsumerState<_ThemerPage> createState() => _ThemerPageState();
}

class _ThemerPageState extends ConsumerState<_ThemerPage> {
  void _restartAuto() {
    _autoArt = null;
    _autoColors = {};
    enhancerFollowArt(ref.read(currentMediaItemProvider).value?.artUri);
  }

  Future<void> _save() async {
    setState(() {});
    enhancerRefresh();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('enhancer_theme_on', _themeOn);
    await prefs.setBool('enhancer_theme_auto', _autoTheme);
    await prefs.setString('enhancer_theme_auto_style', _autoStyle);
    await prefs.setString('enhancer_theme_gen_style', _generateStyle);
    await prefs.setInt('enhancer_theme_base', _baseColor.toARGB32());
    for (final part in _themeParts.keys) {
      final color = _themeColors[part];
      if (color == null) {
        await prefs.remove('enhancer_theme_$part');
      } else {
        await prefs.setInt('enhancer_theme_$part', color.toARGB32());
      }
    }
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _stylePicker(String value, ValueChanged<String> onChanged) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Wrap(
      spacing: 8,
      children: [
        for (final style in _styles)
          ChoiceChip(
            label: Text('${style[0].toUpperCase()}${style.substring(1)}'),
            selected: value == style,
            onSelected: (_) => onChanged(style),
          ),
      ],
    ),
  );

  Widget _colorRow(String label, Color? color, ValueChanged<Color?> onChanged) =>
      ListTile(
        title: Text(label),
        trailing: CircleAvatar(
          radius: 14,
          backgroundColor: color ?? Colors.grey,
        ),
        onTap: () async {
          final picked = await enhancerPickColor(
            context,
            color ?? Theme.of(context).colorScheme.primary,
          );
          if (picked != null) onChanged(picked);
        },
        onLongPress: () => onChanged(null),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Themer')),
    body: ListView(
      padding: const EdgeInsets.only(bottom: 120),
      children: [
        SettingsSwitchItem(
          title: 'Enabled',
          subtitle: 'Apply your theme to the app',
          value: _themeOn,
          onChanged: (value) {
            _themeOn = value;
            _restartAuto();
            _save();
          },
        ),
        _heading('Generate theme'),
        _colorRow('Base colour', _baseColor, (color) {
          _baseColor = color ?? const Color(0xff0077b6);
          _save();
        }),
        _stylePicker(_generateStyle, (style) {
          _generateStyle = style;
          _save();
        }),
        Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: () {
              _themeColors
                ..clear()
                ..addAll(_palette(_baseColor, _generateStyle));
              _themeOn = true;
              _save();
            },
            child: const Text('Generate theme'),
          ),
        ),
        _heading('Auto theme'),
        SettingsSwitchItem(
          title: 'Match current song',
          subtitle: 'Generate a theme from the current artwork',
          value: _autoTheme,
          onChanged: (value) {
            _autoTheme = value;
            if (value) _themeOn = true;
            _restartAuto();
            _save();
          },
        ),
        _stylePicker(_autoStyle, (style) {
          _autoStyle = style;
          _restartAuto();
          _save();
        }),
        _heading('Complete control'),
        for (final MapEntry(key: part, value: label) in _themeParts.entries)
          _colorRow(label, _themeColors[part], (color) {
            if (color == null) {
              _themeColors.remove(part);
            } else {
              _themeColors[part] = color;
              _themeOn = true;
            }
            _save();
          }),
        ListTile(
          leading: const Icon(Icons.restart_alt),
          title: const Text('Reset theme'),
          onTap: () {
            _themeColors.clear();
            _themeOn = false;
            _autoTheme = false;
            _restartAuto();
            _save();
          },
        ),
      ],
    ),
  );
}

// ----------------------------------------------------------- Colour picker

Future<Color?> enhancerPickColor(BuildContext context, Color start) =>
    showDialog<Color>(
      context: context,
      builder: (_) => _ColorDialog(start),
    );

class _ColorDialog extends StatefulWidget {
  const _ColorDialog(this.start);

  final Color start;

  @override
  State<_ColorDialog> createState() => _ColorDialogState();
}

class _ColorDialogState extends State<_ColorDialog> {
  static const double _width = 260;
  static const double _height = 180;

  late HSVColor _hsv = HSVColor.fromColor(widget.start);
  late final _hex = TextEditingController(text: _code(widget.start));

  static String _code(Color color) => (color.toARGB32() & 0xffffff)
      .toRadixString(16)
      .padLeft(6, '0')
      .toUpperCase();

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _show(HSVColor hsv) => setState(() {
    _hsv = hsv;
    _hex.text = _code(hsv.toColor());
  });

  void _square(Offset at) => _show(
    _hsv
        .withSaturation((at.dx / _width).clamp(0.0, 1.0))
        .withValue(1 - (at.dy / _height).clamp(0.0, 1.0)),
  );

  void _hue(Offset at) =>
      _show(_hsv.withHue((at.dx / _width).clamp(0.0, 1.0) * 360));

  Widget _knob(Color color) => Container(
    width: 22,
    height: 22,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 3),
      boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 4)],
    ),
  );

  Widget _fill(List<Color> colors, {bool down = false}) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(14),
      gradient: LinearGradient(
        begin: down ? Alignment.topCenter : Alignment.centerLeft,
        end: down ? Alignment.bottomCenter : Alignment.centerRight,
        colors: colors,
      ),
    ),
    child: const SizedBox.expand(),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    content: SizedBox(
      width: _width,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onPanDown: (d) => _square(d.localPosition),
              onPanUpdate: (d) => _square(d.localPosition),
              child: SizedBox(
                width: _width,
                height: _height,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _fill([
                      Colors.white,
                      HSVColor.fromAHSV(1, _hsv.hue, 1, 1).toColor(),
                    ]),
                    _fill([Colors.transparent, Colors.black], down: true),
                    Positioned(
                      left: _hsv.saturation * _width - 11,
                      top: (1 - _hsv.value) * _height - 11,
                      child: _knob(_hsv.toColor()),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            GestureDetector(
              onPanDown: (d) => _hue(d.localPosition),
              onPanUpdate: (d) => _hue(d.localPosition),
              child: SizedBox(
                width: _width,
                height: 28,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _fill([
                      for (var h = 0; h <= 360; h += 60)
                        HSVColor.fromAHSV(1, (h % 360).toDouble(), 1, 1).toColor(),
                    ]),
                    Positioned(
                      left: _hsv.hue / 360 * _width - 11,
                      top: 3,
                      child: _knob(
                        HSVColor.fromAHSV(1, _hsv.hue % 360, 1, 1).toColor(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final value in const [
                  0xff1ed760, 0xff0071e3, 0xffaf52de, 0xffff2d55,
                  0xffff9500, 0xffffcc00, 0xff000000, 0xffffffff,
                ])
                  GestureDetector(
                    onTap: () => _show(HSVColor.fromColor(Color(value))),
                    child: _knob(Color(value)),
                  ),
              ],
            ),
            TextField(
              controller: _hex,
              maxLength: 6,
              decoration: const InputDecoration(prefixText: '#', counterText: ''),
              onSubmitted: (text) {
                final value = int.tryParse(text, radix: 16);
                if (value != null && text.length == 6) {
                  _show(HSVColor.fromColor(Color(0xff000000 | value)));
                }
              },
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context, _hsv.toColor()),
        child: const Text('Use'),
      ),
    ],
  );
}

// ------------------------------------------------------------ M3U8 export

bool _m3uOn = false;
bool _m3uSorted = false;
String? _m3uFolder;
Timer? _m3uTimer;


/// What the last save or read did, shown under the switch.
final _m3uStatus = ValueNotifier<String>('');

String _safeName(String name) =>
    name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();

/// One file name per playlist, numbered when two share a name.
Map<String, String> _fileNames(Iterable<(String, String)> playlists) {
  final names = <String, String>{};
  for (final (id, name) in playlists) {
    var stem = _safeName(name);
    for (var i = 2; names.containsValue(stem); i++) {
      stem = '${_safeName(name)} ($i)';
    }
    names[id] = stem;
  }
  return names;
}

/// Which of [tracks] have a file on this device.
Future<List<String?>> _paths(Ref ref, List<Track> tracks) => ref
    .read(playbackProvider.notifier)
    .resolveTrackFilePaths(tracks);

/// Writes beside the file, then swaps it in, so a force stop never leaves
/// half a playlist behind. Unchanged files are left alone.
Future<void> _replace(String path, List<int> bytes) async {
  final file = File(path);
  if (await file.exists() &&
      sha1.convert(await file.readAsBytes()) == sha1.convert(bytes)) {
    return;
  }
  final part = File('$path.tmp');
  await part.writeAsBytes(bytes, flush: true);
  await part.rename(path);
}

/// Called after every change to the library's playlists.
void enhancerExportPlaylists(Ref ref) {
  _m3uTimer?.cancel();
  _m3uTimer = Timer(const Duration(milliseconds: 500), () => _writePlaylists(ref));
}

Future<void> _writePlaylists(Ref ref) async {
  await loadEnhancer();
  final folder = _m3uFolder;
  if (!_m3uOn || folder == null || !ref.mounted) return;
  try {
    final notifier = ref.read(libraryCollectionsProvider.notifier);
    await notifier.ensurePlaylistLoaded('');
    await notifier.ensurePlaylistsLoaded([
      for (final p in ref.read(libraryCollectionsProvider).playlists) p.id,
    ]);
    final playlists = ref.read(libraryCollectionsProvider).playlists;
    final names = _fileNames([for (final p in playlists) (p.id, p.name)]);
    for (final playlist in playlists) {
      final shown = _m3uSorted
          ? sortCollectionEntries(
              playlist.tracks,
              ref.read(collectionTrackSortsProvider)[playlistTrackSortKey(
                    playlist.id,
                  )] ??
                  CollectionTrackSort.custom,
            )
          : playlist.tracks;
      final tracks = [for (final entry in shown) entry.track];
      final paths = await _paths(ref, tracks);
      final text = StringBuffer('#EXTM3U\n');
      for (var i = 0; i < tracks.length; i++) {
        final found = paths[i];
        if (found == null) continue;
        final path = M3uPlaylistService.exportPathFor(found);
        if (path == null) continue;
        final track = tracks[i];
        final artist = track.artistName.trim();
        text
          ..writeln(
            '#EXTINF:${track.duration > 0 ? track.duration : -1},'
            '${artist.isEmpty ? track.name : '$artist - ${track.name}'}',
          )
          // Beside the music, only the file name, like Mornye's own export
          ..writeln(
            path.startsWith('$folder/')
                ? path.substring(folder.length + 1)
                : path,
          );
      }
      final stem = names[playlist.id]!;
      await _replace('$folder/$stem.m3u8', utf8.encode(text.toString()));
      final cover = playlist.coverImagePath;
      if (cover != null && await File(cover).exists()) {
        await _replace('$folder/$stem.jpg', await File(cover).readAsBytes());
      }
    }
    // Deleted or renamed in the app: remove what was written for the old name
    final prefs = await SharedPreferences.getInstance();
    for (final old in prefs.getStringList('enhancer_m3u_names') ?? const []) {
      if (names.containsValue(old)) continue;
      for (final type in const ['m3u8', 'jpg']) {
        final file = File('$folder/$old.$type');
        if (await file.exists()) await file.delete();
      }
    }
    await prefs.setStringList('enhancer_m3u_names', names.values.toList());
    _m3uStatus.value = 'Saved ${names.length} playlists';
  } catch (error) {
    _m3uStatus.value = 'Could not save: $error';
  }
}

/// Rewrites sorted files when a playlist's sort changes.
void enhancerStartPlaylistSync(WidgetRef ref) => ref.read(_playlistSync);

final _playlistSync = Provider<Ref>((ref) {
  ref.listen(
    collectionTrackSortsProvider,
    (_, _) => enhancerExportPlaylists(ref),
  );
  return ref;
});

class _M3uSettings extends ConsumerStatefulWidget {
  const _M3uSettings();

  @override
  ConsumerState<_M3uSettings> createState() => _M3uSettingsState();
}

class _M3uSettingsState extends ConsumerState<_M3uSettings> {
  /// Writes every playlist now, then keeps the folder and library in step.
  Future<void> _start() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('enhancer_m3u', _m3uOn);
    if (!_m3uOn) return;
    if (Platform.isAndroid &&
        !(await Permission.manageExternalStorage.request()).isGranted) {
      _m3uStatus.value = 'Allow "All files access" for Mornye NEXT first';
      return;
    }
    if (_m3uFolder == null) {
      // ignore: deprecated_member_use
      final folder = await FilePicker.getDirectoryPath();
      if (folder == null) return;
      _m3uFolder = folder;
    }
    if (!mounted) return;
    setState(() {});
    await prefs.setString('enhancer_m3u_folder', _m3uFolder!);
    _m3uStatus.value = 'Saving…';
    final Ref store = ref.read(_playlistSync);
    await _writePlaylists(store);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: _m3uStatus,
    builder: (context, status, _) => Column(
      children: [
        SettingsSwitchItem(
          title: 'Save playlists as M3U8',
          subtitle: status.isEmpty
              ? 'Writes a file when a playlist changes'
              : status,
          value: _m3uOn,
          onChanged: (value) {
            setState(() => _m3uOn = value);
            _start();
          },
        ),
        SettingsSwitchItem(
          title: 'Save in the current sort order',
          subtitle: 'Files follow the sort picked in each playlist',
          value: _m3uSorted,
          onChanged: (value) async {
            setState(() => _m3uSorted = value);
            final prefs = await SharedPreferences.getInstance();
            await prefs.setBool('enhancer_m3u_sorted', value);
            if (_m3uOn) {
              enhancerExportPlaylists(ref.read(_playlistSync));
            }
          },
        ),
        ListTile(
          title: const Text('Playlist folder'),
          subtitle: Text(_m3uFolder ?? 'Not chosen'),
          onTap: () {
            setState(() {
              _m3uFolder = null;
              _m3uOn = true;
            });
            _start();
          },
        ),
      ],
    ),
  );
}


// --------------------------------------------------------- Preview controls

/// Puts play/pause and a seekable wave under the song being previewed.
class EnhancerPreviewRow extends ConsumerWidget {
  const EnhancerPreviewRow({super.key, required this.url, required this.child});

  final String? url;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(
      previewPlayerProvider.select((s) => s.isActiveUrl(url?.trim())),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [child, if (active) const _PreviewStrip()],
    );
  }
}

class _PreviewStrip extends ConsumerStatefulWidget {
  const _PreviewStrip();

  @override
  ConsumerState<_PreviewStrip> createState() => _PreviewStripState();
}

class _PreviewStripState extends ConsumerState<_PreviewStrip>
    with SingleTickerProviderStateMixin {
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  double? _drag;

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(previewPlayerProvider);
    final player = ref.read(previewPlayerProvider.notifier);
    final playing = state.status == PreviewStatus.playing;
    if (playing && !_wave.isAnimating) _wave.repeat();
    if (!playing && _wave.isAnimating) _wave.stop();

    final total = state.duration.inMilliseconds;
    final at = total == 0
        ? 0.0
        : (state.position.inMilliseconds / total).clamp(0.0, 1.0);
    final shown = _drag ?? at;
    final seconds = (shown * total / 1000).round();
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 16, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: playing ? 'Pause preview' : 'Play preview',
            onPressed: state.status == PreviewStatus.loading
                ? null
                : () => playing ? player.pause() : player.resume(),
            icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, size) {
                double fraction(Offset point) =>
                    (point.dx / size.maxWidth).clamp(0.0, 1.0);
                void seek(double to) {
                  if (total > 0) {
                    player.seek(Duration(milliseconds: (to * total).round()));
                  }
                }

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => seek(fraction(d.localPosition)),
                  onHorizontalDragUpdate: (d) =>
                      setState(() => _drag = fraction(d.localPosition)),
                  onHorizontalDragEnd: (_) {
                    final to = _drag;
                    setState(() => _drag = null);
                    if (to != null) seek(to);
                  },
                  onHorizontalDragCancel: () => setState(() => _drag = null),
                  child: SizedBox(
                    height: 36,
                    child: CustomPaint(
                      size: Size(size.maxWidth, 36),
                      painter: _WavePainter(
                        _wave,
                        shown,
                        scheme.primary,
                        scheme.onSurface.withValues(alpha: 0.25),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
    );
  }
}

/// Moving bars, filled up to the playhead. They are decoration, not analysis.
class _WavePainter extends CustomPainter {
  _WavePainter(this.phase, this.progress, this.played, this.rest)
    : super(repaint: phase);

  final Animation<double> phase;
  final double progress;
  final Color played;
  final Color rest;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 5.0;
    final paint = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final turn = phase.value * 2 * math.pi;
    for (var x = 2.0, i = 0; x < size.width; x += step, i++) {
      final shape = 0.35 + 0.65 * math.sin(i * 0.53).abs();
      final move = 0.65 + 0.35 * math.sin(turn + i * 0.8);
      final half = size.height / 2 * shape * move;
      paint.color = x / size.width <= progress ? played : rest;
      canvas.drawLine(
        Offset(x, size.height / 2 - half),
        Offset(x, size.height / 2 + half),
        paint,
      );
    }
    canvas.drawCircle(
      Offset(size.width * progress, size.height / 2),
      6,
      Paint()..color = played,
    );
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.progress != progress || old.played != played || old.rest != rest;
}
