import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'strings.dart';

void main() => runApp(const PixelFoxApp());

const fox = Color(0xFFC95A1E);

class PixelFoxApp extends StatelessWidget {
  const PixelFoxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: S.lang,
      builder: (context, _, _) => MaterialApp(
        title: 'Pixel Fox Mapper',
        debugShowCheckedModeBanner: false,
        themeMode: ThemeMode.dark,
        darkTheme: ThemeData(
          brightness: Brightness.dark,
          colorScheme: ColorScheme.fromSeed(
              seedColor: fox, brightness: Brightness.dark, primary: fox),
          scaffoldBackgroundColor: const Color(0xFF14110F),
          useMaterial3: true,
        ),
        theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: fox)),
        home: const HomeScreen(),
      ),
    );
  }
}
