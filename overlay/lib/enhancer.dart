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
