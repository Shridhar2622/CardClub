import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const _channel = MethodChannel('cardclub/profile');
final displayName = ValueNotifier<String>('');

Future<void> loadName() async {
  try {
    displayName.value = await _channel.invokeMethod<String>('name') ?? '';
  } on MissingPluginException {
    // Local widget tests do not have the Android preferences channel.
  } on PlatformException {
    displayName.value = '';
  }
}

Future<void> editName(
  BuildContext context, {
  bool first = false,
  SessionController? session,
}) async {
  var value = displayName.value;
  final result = await showDialog<String>(
    context: context,
    barrierDismissible: !first,
    builder: (context) => PopScope(
      canPop: !first,
      child: AlertDialog(
        backgroundColor: const Color(0xff0a211a),
        title: Text(first ? 'What should we call you?' : 'Display name'),
        content: TextFormField(
          initialValue: value,
          autofocus: true,
          maxLength: 24,
          textCapitalization: TextCapitalization.words,
          inputFormatters: [
            FilteringTextInputFormatter.deny(RegExp(r'[\x00-\x1f\x7f]')),
            LengthLimitingTextInputFormatter(24),
          ],
          decoration: const InputDecoration(
            labelText: 'Your name',
            helperText: 'Shown to everyone at the table',
          ),
          onChanged: (text) => value = text,
          onFieldSubmitted: (text) {
            if (text.trim().isNotEmpty) Navigator.pop(context, text.trim());
          },
        ),
        actions: [
          if (!first)
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          FilledButton(
            onPressed: () {
              if (value.trim().isNotEmpty) Navigator.pop(context, value.trim());
            },
            child: Text(first ? 'Continue' : 'Save'),
          ),
        ],
      ),
    ),
  );
  if (result == null || !context.mounted) return;
  if (session != null && !await session.rename(result)) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Reconnect to the room to change your name.'),
        ),
      );
    }
    return;
  }
  displayName.value = result;
  try {
    await _channel.invokeMethod<void>('save', result);
  } on PlatformException {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save your name on this device.'),
        ),
      );
    }
  } on MissingPluginException {
    // Keep the in-memory preference when running outside Android.
  }
}

class NameButton extends ConsumerWidget {
  const NameButton({super.key, this.inRoom = true});
  final bool inRoom;
  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    tooltip: 'Change display name',
    icon: const Icon(Icons.person_outline),
    onPressed: () => editName(
      context,
      session: inRoom ? ref.read(sessionControllerProvider.notifier) : null,
    ),
  );
}
