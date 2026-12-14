import 'package:flutter/material.dart';

import 'deck.dart';
import 'screens/home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final deck = Deck();
  await deck.init();
  runApp(AshDeckApp(deck: deck));
}

class AshDeckApp extends StatelessWidget {
  final Deck deck;
  const AshDeckApp({super.key, required this.deck});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AshDeck',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF6366F1),
      ),
      home: HomeScreen(deck: deck),
    );
  }
}
