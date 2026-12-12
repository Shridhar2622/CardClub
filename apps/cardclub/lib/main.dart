import 'dart:async';

import 'package:cardclub/spike/spike_client_screen.dart';
import 'package:cardclub/spike/spike_host_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  runApp(const CardClubApp());
}

/// Root widget for the Phase 1 network spike.
class CardClubApp extends StatelessWidget {
  /// Creates the root app widget.
  const CardClubApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CardClub Phase 1 Spike',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const SpikeHomeScreen(),
    );
  }
}

/// Role selector screen for the Phase 1 network spike.
class SpikeHomeScreen extends StatelessWidget {
  /// Creates the spike home screen.
  const SpikeHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('CardClub — Phase 1 Network Spike')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text(
                'Connect 3 Android phones to the same phone hotspot, then pick a role:',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: () {
                  unawaited(
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SpikeHostScreen(),
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.qr_code_2),
                label: const Text('Host (Run Authority + Show QR)'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  unawaited(
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SpikeClientScreen(),
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Join (Scan QR / Manual IP)'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
