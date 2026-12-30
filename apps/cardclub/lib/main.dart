import 'dart:async';

import 'package:cardclub/features/bluff/latency_diagnostics_screen.dart';
import 'package:cardclub/features/feedback/animation_lab_screen.dart';
import 'package:cardclub/features/feedback/animations_settings_screen.dart';
import 'package:cardclub/features/hand_view/bluff_route.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/lobby/create_bluff_game_screen.dart';
import 'package:cardclub/features/lobby/display_name.dart';
import 'package:cardclub/features/lobby/game_catalog.dart';
import 'package:cardclub/features/feedback/cardclub_feedback.dart';
import 'package:cardclub/features/lobby/game_library_screen.dart';
import 'package:cardclub/features/lobby/host_lobby_screen.dart';
import 'package:cardclub/features/lobby/join_game_screen.dart';
import 'package:cardclub/features/role_select/home_card_fan.dart';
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

/// CardClub Homepage: Host Game, Join Game, Explore Games, and Settings.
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

  Future<void> _openSettings(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF121212),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final prefs = ref.watch(cardClubFeedbackProvider);
          final feedback = ref.read(cardClubFeedbackProvider.notifier);
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Text(
                      'Settings',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  ValueListenableBuilder<String>(
                    valueListenable: displayName,
                    builder: (_, name, _) => ListTile(
                      leading: const Icon(
                        Icons.person_outline,
                        color: Colors.white70,
                      ),
                      title: const Text(
                        'Display Name',
                        style: TextStyle(color: Colors.white),
                      ),
                      subtitle: Text(
                        name.isEmpty ? 'Not set' : name,
                        style: const TextStyle(color: Color(0xFFA1A1AA)),
                      ),
                      trailing: const Icon(
                        Icons.edit_outlined,
                        color: kCardClubGreen,
                        size: 18,
                      ),
                      onTap: () => editName(ctx),
                    ),
                  ),
                  SwitchListTile(
                    activeThumbColor: kCardClubGreen,
                    title: const Text(
                      'Sounds',
                      style: TextStyle(color: Colors.white),
                    ),
                    value: prefs.sounds,
                    onChanged: (value) => unawaited(feedback.setSounds(value)),
                  ),
                  SwitchListTile(
                    activeThumbColor: kCardClubGreen,
                    title: const Text(
                      'Haptics',
                      style: TextStyle(color: Colors.white),
                    ),
                    value: prefs.haptics,
                    onChanged: (value) => unawaited(feedback.setHaptics(value)),
                  ),
                  ListTile(
                    title: const Text(
                      'Animations',
                      style: TextStyle(color: Colors.white),
                    ),
                    trailing: const Icon(
                      Icons.chevron_right,
                      color: Colors.white54,
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      unawaited(
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const AnimationsSettingsScreen(),
                          ),
                        ),
                      );
                    },
                  ),
                  const Divider(color: Color(0xFF292929), height: 16),
                  Theme(
                    data: Theme.of(ctx)
                        .copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      initiallyExpanded: false,
                      iconColor: Colors.white54,
                      collapsedIconColor: Colors.white54,
                      title: const Text(
                        'Advanced',
                        style: TextStyle(
                          color: Color(0xFFA1A1AA),
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      children: <Widget>[
                        ListTile(
                          leading: const Icon(
                            Icons.speed_outlined,
                            color: Colors.white54,
                          ),
                          title: const Text(
                            'Latency & Render Diagnostics',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 14,
                            ),
                          ),
                          onTap: () {
                            Navigator.of(ctx).pop();
                            unawaited(
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      const LatencyDiagnosticsScreen(),
                                ),
                              ),
                            );
                          },
                        ),
                        if (kDebugMode) ...<Widget>[
                          ListTile(
                            leading: const Icon(
                              Icons.tune,
                              color: Colors.white54,
                            ),
                            title: const Text(
                              'Animation Lab (Dev)',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 14,
                              ),
                            ),
                            onTap: () {
                              Navigator.of(ctx).pop();
                              unawaited(
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const AnimationLabScreen(),
                                  ),
                                ),
                              );
                            },
                          ),
                          ListTile(
                            leading: const Icon(
                              Icons.play_arrow,
                              color: kCardClubGreen,
                            ),
                            title: const Text(
                              'Local Pass-and-Play Bluff (Dev)',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 14,
                              ),
                            ),
                            onTap: () {
                              Navigator.of(ctx).pop();
                              unawaited(
                                Navigator.of(context).push(
                                  BluffRoute(
                                    builder: (_) =>
                                        const CreateBluffGameScreen(),
                                  ),
                                ),
                              );
                            },
                          ),
                          ListTile(
                            leading: const Icon(
                              Icons.qr_code_2,
                              color: Colors.white54,
                            ),
                            title: const Text(
                              'Phase 1 Spike Host (Dev)',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 14,
                              ),
                            ),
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
                              color: Colors.white54,
                            ),
                            title: const Text(
                              'Phase 1 Spike Join (Dev)',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 14,
                              ),
                            ),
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
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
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
        toolbarHeight: 44,
        actions: <Widget>[
          IconButton(
            tooltip: 'Settings',
            onPressed: () => unawaited(_openSettings(context)),
            icon: const Icon(Icons.settings_outlined, color: Colors.white70),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxHeight < 560;
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 24).clamp(
                    0.0,
                    double.infinity,
                  ),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: IntrinsicHeight(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          if (!compact) const Spacer(flex: 1),
                          Center(
                            child: HomeCardFan(cardWidth: compact ? 52 : 62),
                          ),
                          SizedBox(height: compact ? 10 : 14),
                          const Text(
                            'CardClub',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 32,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.8,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Center(
                            child: ValueListenableBuilder<String>(
                              valueListenable: displayName,
                              builder: (context, name, _) => InkWell(
                                borderRadius: BorderRadius.circular(20),
                                onTap: () => unawaited(editName(context)),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Flexible(
                                        child: Text(
                                          name.isEmpty ? 'Set Name' : name,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFFA1A1AA),
                                            fontSize: 15,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      const Icon(
                                        Icons.edit_outlined,
                                        size: 15,
                                        color: kCardClubGreen,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: compact ? 18 : 28),
                          ElevatedButton.icon(
                            onPressed: () {
                              unawaited(
                                Navigator.of(context).push(
                                  BluffRoute(
                                    builder: (_) => HostLobbyScreen(
                                      hostName: displayName.value,
                                    ),
                                  ),
                                ),
                              );
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: kCardClubGreen,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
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
                                  BluffRoute(
                                    builder: (_) => const JoinGameScreen(),
                                  ),
                                ),
                              );
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Color(0xFF292929)),
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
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
                          Material(
                            color: const Color(0xFF121212),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: const BorderSide(color: Color(0xFF292929)),
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () {
                                unawaited(
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => const GameLibraryScreen(
                                        entryContext:
                                            GameLibraryContext.explore,
                                      ),
                                    ),
                                  ),
                                );
                              },
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                child: Row(
                                  children: <Widget>[
                                    Icon(
                                      Icons.grid_view_rounded,
                                      color: kCardClubGreen,
                                      size: 22,
                                    ),
                                    SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          Text(
                                            'Explore Games',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          SizedBox(height: 2),
                                          Text(
                                            'Play offline with bots',
                                            style: TextStyle(
                                              color: Color(0xFFA1A1AA),
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      Icons.chevron_right,
                                      color: Color(0xFFA1A1AA),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (!compact) const Spacer(flex: 2),
                          const SizedBox(height: 16),
                          const Text(
                            'No internet needed',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Color(0xFFA1A1AA),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
