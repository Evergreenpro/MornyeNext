import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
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

/// Which set an icon group is drawn from. [theme] leaves Mornye's choice.
enum EnhancerIconStyle { theme, material, mornye }

enum EnhancerIconGroup {
  playPause('Play and pause'),
  skip('Previous and next'),
  lyrics('Lyrics');

  const EnhancerIconGroup(this.label);
  final String label;
}

final _iconStyles = <EnhancerIconGroup, EnhancerIconStyle>{};

final _variants = <EnhancerIconGroup, List<(List<IconData>, IconData, IconData)>>{
  EnhancerIconGroup.playPause: [
    ([Icons.play_arrow, CupertinoIcons.play_fill], Icons.play_arrow_rounded, CupertinoIcons.play_fill),
    ([Icons.pause, CupertinoIcons.pause_fill], Icons.pause_rounded, CupertinoIcons.pause_fill),
  ],
  EnhancerIconGroup.skip: [
    ([Icons.skip_previous, CupertinoIcons.backward_fill], Icons.skip_previous_rounded, CupertinoIcons.backward_fill),
    ([Icons.skip_next, CupertinoIcons.forward_fill], Icons.skip_next_rounded, CupertinoIcons.forward_fill),
  ],
  EnhancerIconGroup.lyrics: [
    ([Icons.lyrics_outlined, CupertinoIcons.quote_bubble], Icons.lyrics_rounded, CupertinoIcons.quote_bubble),
  ],
};

/// The glyph the person chose in place of [icon].
IconData enhancerIcon(IconData icon) {
  for (final MapEntry(key: group, value: variants) in _variants.entries) {
    for (final (sources, material, mornye) in variants) {
      if (!sources.contains(icon)) continue;
      return switch (_iconStyles[group]) {
        EnhancerIconStyle.material => material,
        EnhancerIconStyle.mornye => mornye,
        _ => icon,
      };
    }
  }
  return icon;
}

/// True for a chosen Material glyph, so Mornye does not swap it back.
bool enhancerKeeps(IconData icon) => _variants.entries.any(
  (entry) =>
      _iconStyles[entry.key] == EnhancerIconStyle.material &&
      entry.value.any((variant) => variant.$2 == icon),
);

Future<void>? _loading;

Future<void> loadEnhancer() =>
    _loading ??= SharedPreferences.getInstance().then((prefs) {
      enhancerOriginalGlass.value = prefs.getBool(_originalGlassKey) ?? true;
      enhancerSameImages.value = prefs.getBool(_sameImagesKey) ?? false;
      for (final group in EnhancerIconGroup.values) {
        final saved = prefs.getString('enhancer_icon_${group.name}');
        _iconStyles[group] =
            EnhancerIconStyle.values.asNameMap()[saved] ??
            EnhancerIconStyle.theme;
      }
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
            ListTile(
              title: const Text('Icons'),
              subtitle: const Text('Pick Material or Mornye for the player'),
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

class _IconsPageState extends State<_IconsPage> {
  Future<void> _choose(EnhancerIconGroup group, EnhancerIconStyle style) async {
    setState(() => _iconStyles[group] = style);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('enhancer_icon_${group.name}', style.name);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Icons')),
    body: ListView(
      children: [
        for (final group in EnhancerIconGroup.values)
          ListTile(
            title: Text(group.label),
            trailing: DropdownButton<EnhancerIconStyle>(
              value: _iconStyles[group] ?? EnhancerIconStyle.theme,
              onChanged: (style) {
                if (style != null) _choose(group, style);
              },
              items: const [
                DropdownMenuItem(value: EnhancerIconStyle.theme, child: Text('Follow theme')),
                DropdownMenuItem(value: EnhancerIconStyle.material, child: Text('Material')),
                DropdownMenuItem(value: EnhancerIconStyle.mornye, child: Text('Mornye')),
              ],
            ),
          ),
        const ListTile(subtitle: Text('Restart the app to apply everywhere.')),
      ],
    ),
  );
}
