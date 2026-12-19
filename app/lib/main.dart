import 'package:material_ui/material_ui.dart';

import 'look.dart';
import 'screens/home_screen.dart';
import 'strings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadLook();
  runApp(const PixelFoxApp());
}

/// Accent colour of the app (Apple blue since v0.12; the name stays for
/// the places that used the old fox orange).
const fox = appleBlue;

class PixelFoxApp extends StatelessWidget {
  const PixelFoxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeMode,
      builder: (context, mode, _) => ValueListenableBuilder<String>(
        valueListenable: S.lang,
        builder: (context, _, _) => MaterialApp(
          title: 'Pixel Fox',
          debugShowCheckedModeBanner: false,
          themeMode: mode,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          home: const HomeScreen(),
        ),
      ),
    );
  }
}
