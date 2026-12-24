import 'dart:async';

import 'package:cardclub/features/hand_view/bluff_route.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/lobby/bot_setup_screen.dart';
import 'package:cardclub/features/lobby/display_name.dart';
import 'package:cardclub/features/lobby/create_bluff_game_screen.dart';
import 'package:cardclub/features/lobby/host_lobby_screen.dart';
import 'package:cardclub/features/lobby/join_game_screen.dart';
import 'package:cardclub/spike/spike_client_screen.dart';
import 'package:cardclub/spike/spike_host_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadName();
  runApp(const ProviderScope(child: CardClubApp()));
}

/// Root widget for CardClub.
class CardClubApp extends StatelessWidget {
  /// Creates the root app widget.
  const CardClubApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CardClub',
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: Colors.black,
        colorScheme: const ColorScheme.dark(
          primary: kCardClubGreen,
          surface: Colors.black,
        ),
      ),
      home: const CardClubHomeScreen(),
    );
  }
}

/// Production Home Screen: Host Game and Join Game.
class CardClubHomeScreen extends StatefulWidget {
  /// Creates the home screen.
  const CardClubHomeScreen({super.key});
  @override
  State<CardClubHomeScreen> createState() => _HomeState();
}

class _HomeState extends State<CardClubHomeScreen> {
  @override
  void initState() {
    super.initState();
    if (displayName.value.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && displayName.value.isEmpty) {
          unawaited(editName(context, first: true));
        }
      });
    }
  }

  void _openDevMenu(BuildContext context) {
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: const Color(0xFF121212),
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.play_arrow, color: kCardClubGreen),
                title: const Text('Local Pass-and-Play Bluff (Dev)'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  unawaited(
                    Navigator.of(context).push(
                      BluffRoute(builder: (_) => const CreateBluffGameScreen()),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.qr_code_2, color: Colors.white70),
                title: const Text('Phase 1 Spike Host (Dev)'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  unawaited(
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SpikeHostScreen(),
                      ),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.qr_code_scanner,
                  color: Colors.white70,
                ),
                title: const Text('Phase 1 Spike Join (Dev)'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  unawaited(
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SpikeClientScreen(),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        elevation: 0,
        actions: <Widget>[
          if (kDebugMode)
            IconButton(
              tooltip: 'Dev Tools',
              onPressed: () => _openDevMenu(context),
              icon: const Icon(Icons.build_outlined, color: Colors.white38),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Icon(
                    Icons.style_rounded,
                    color: kCardClubGreen,
                    size: 48,
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'CardClub',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1,
                    ),
                  ),
                  const SizedBox(height: 4),
                  ValueListenableBuilder<String>(
                    valueListenable: displayName,
                    builder: (context, name, _) => TextButton.icon(
                      onPressed: () => editName(context),
                      icon: const Icon(Icons.edit_outlined, size: 15),
                      label: Text(name, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Play together',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Same Wi-Fi or hotspot · No internet needed',
                    style: TextStyle(color: Colors.white60, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: () {
                      unawaited(
                        Navigator.of(context).push(
                          BluffRoute(
                            builder: (_) =>
                                HostLobbyScreen(hostName: displayName.value),
                          ),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kCardClubGreen,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                    ),
                    icon: const Icon(Icons.wifi_tethering),
                    label: const Text(
                      'Host Game',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () {
                      unawaited(
                        Navigator.of(context).push(
                          BluffRoute(builder: (_) => const JoinGameScreen()),
                        ),
                      );
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFF444444)),
                      padding: const EdgeInsets.symmetric(vertical: 15),
                    ),
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text(
                      'Join Game',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Divider(color: Color(0xff252525)),
                  const SizedBox(height: 16),
                  TextButton.icon(
                    onPressed: () {
                      unawaited(
                        Navigator.of(context).push(
                          BluffRoute(builder: (_) => const BotSetupScreen()),
                        ),
                      );
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: kCardClubGreen,
                      backgroundColor: const Color(0xff0a2015),
                      padding: const EdgeInsets.symmetric(vertical: 15),
                    ),
                    icon: const Icon(Icons.smart_toy_outlined),
                    label: const Text(
                      'Play with Bots',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
