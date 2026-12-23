import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _originalGlassKey = 'enhancer_original_glass';

/// Draws the phone bar the way Mornye 5.5.1 did.
final enhancerOriginalGlass = ValueNotifier<bool>(true);

Future<void>? _loading;

Future<void> loadEnhancer() => _loading ??= SharedPreferences.getInstance().then(
  (prefs) => enhancerOriginalGlass.value =
      prefs.getBool(_originalGlassKey) ?? true,
);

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
      appBar: AppBar(title: const Text('MornyeEnhancer')),
      body: ValueListenableBuilder<bool>(
        valueListenable: enhancerOriginalGlass,
        builder: (context, original, _) => ListView(
          children: [
            SettingsSwitchItem(
              title: 'Original navigation bar',
              subtitle: 'Draw the glass bar the 5.5.1 way',
              value: original,
              onChanged: _setOriginalGlass,
              showDivider: false,
            ),
          ],
        ),
      ),
    );
  }
}
