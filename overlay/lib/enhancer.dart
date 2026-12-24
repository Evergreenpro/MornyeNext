import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
    });

Future<void> _setOriginalGlass(bool value) async {
  enhancerOriginalGlass.value = value;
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
                subtitle: 'Show your uploads everywhere. Restart to apply fully',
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
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('enhancer_hide_download', value);
                },
              ),
            ),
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
        const ListTile(subtitle: Text('Restart the app to apply everywhere.')),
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
    final prefs = await SharedPreferences.getInstance();
    if (color == null) {
      await prefs.remove('enhancer_accent');
    } else {
      await prefs.setInt('enhancer_accent', color.toARGB32());
    }
  }

  Future<void> _pick() async {
    var hsv = HSVColor.fromColor(enhancerAccent ?? const Color(0xff0071e3));
    final color = await showDialog<Color>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) {
          Widget slider(String label, double value, double max, HSVColor Function(double) to) => Row(
            children: [
              SizedBox(width: 80, child: Text(label)),
              Expanded(
                child: Slider(
                  value: value,
                  max: max,
                  onChanged: (v) => setDialog(() => hsv = to(v)),
                ),
              ),
            ],
          );
          return AlertDialog(
            title: const Text('Accent colour'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(radius: 28, backgroundColor: hsv.toColor()),
                slider('Hue', hsv.hue, 360, hsv.withHue),
                slider('Strength', hsv.saturation, 1, hsv.withSaturation),
                slider('Brightness', hsv.value, 1, hsv.withValue),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, hsv.toColor()),
                child: const Text('Use'),
              ),
            ],
          );
        },
      ),
    );
    if (color != null) await _save(color);
  }

  @override
  Widget build(BuildContext context) => ListTile(
    title: const Text('Custom accent colour'),
    subtitle: const Text('Restart the app to apply. Hold to reset'),
    trailing: CircleAvatar(
      radius: 14,
      backgroundColor: enhancerAccent ?? Colors.grey,
    ),
    onTap: _pick,
    onLongPress: () => _save(null),
  );
}

Future<bool> _isSaved(dynamic ref, Track track) async {
  final history = ref.read(downloadHistoryProvider.notifier);
  if (await history.findByTrackAndArtistAsync(track.name, track.artistName) !=
      null) {
    return true;
  }
  final local = await ref
      .read(localLibraryProvider.notifier)
      .findExistingAsync(
        isrc: track.isrc,
        trackName: track.name,
        artistName: track.artistName,
      );
  return local != null;
}

Future<bool> enhancerAllDownloaded(WidgetRef ref, List<Track> tracks) async {
  if (tracks.isEmpty) return false;
  for (final track in tracks) {
    if (!await _isSaved(ref, track)) return false;
  }
  return true;
}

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
