import 'package:flutter/material.dart';

import '../core/practice_chips.dart';
import '../game/practice_controller.dart';
import '../settings.dart';
import 'theme.dart';

/// Sound, music, vibration and practice chip reset.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.settings, this.controller});
  final AppSettings settings;
  final PracticeController? controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings'), backgroundColor: TpColors.panel),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SwitchListTile(
              title: const Text('Sound effects'),
              subtitle: const Text('Dealing, chips, turn and win sounds'),
              value: settings.sound,
              onChanged: (v) => settings.setSound(v),
            ),
            SwitchListTile(
              title: const Text('Music'),
              subtitle: const Text('Quiet background music at the table'),
              value: settings.music,
              onChanged: (v) => settings.setMusic(v),
            ),
            SwitchListTile(
              title: const Text('Vibration'),
              subtitle: const Text('Short tap on your turn and when you win'),
              value: settings.vibration,
              onChanged: (v) => settings.setVibration(v),
            ),
            const Divider(height: 32),
            const Text('Practice chips', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            const Text(
              'Practice chips are virtual. They have no money value and cannot be bought, withdrawn or exchanged.',
              style: TextStyle(color: TpColors.muted),
            ),
            const SizedBox(height: 12),
            TpButton(
              label: 'Reset practice chips to ${PracticeChips.startingBalance}',
              color: TpColors.danger,
              icon: Icons.restart_alt,
              onPressed: () => _confirmReset(context),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmReset(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TpColors.panel,
        title: const Text('Reset practice chips?'),
        content: Text('Your chips go back to ${PracticeChips.startingBalance}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reset')),
        ],
      ),
    );
    if (ok != true) return;
    final c = controller;
    if (c != null) {
      await c.resetChips();
    } else {
      final chips = await PracticeChips.load(MemoryKeyValueStore());
      await chips.reset();
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Practice chips reset.')));
    }
  }
}
