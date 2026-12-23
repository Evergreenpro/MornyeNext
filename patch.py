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

edit('android/app/build.gradle.kts', 'applicationId = "com.zarz.mornye"', 'applicationId = "io.github.evergreenpro.MornyeEnhancer"')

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
print('patched')
