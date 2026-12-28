import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'phone/map_screen.dart';
import 'phone/spot_store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Sideways, the keyboard covers the code and "Save".
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(MainApp(store: SpotStore()));
}

class MainApp extends StatelessWidget {
  const MainApp({super.key, required this.store});

  final SpotStore store;

  @override
  Widget build(BuildContext context) {
    // The app is light or dark, like the rest of the phone.
    return MaterialApp(
      title: 'Lampion',
      theme: ThemeData(colorSchemeSeed: Colors.orange),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.orange,
        brightness: Brightness.dark,
      ),
      home: MapScreen(store: store),
    );
  }
}
