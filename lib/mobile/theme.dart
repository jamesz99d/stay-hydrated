import 'package:material_ui/material_ui.dart';

ThemeData appTheme(Brightness b) => ThemeData(
      colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2997FF), brightness: b),
      fontFamily: 'MiSans',
      useMaterial3: true,
    );
