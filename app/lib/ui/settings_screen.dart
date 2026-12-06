import 'package:material_ui/material_ui.dart' hide Card, Table;

import '../core/practice_chips.dart';
import '../game/practice_controller.dart';
import '../settings.dart';
import 'theme.dart';
import 'tp_scaffold.dart';

/// Sound, music, vibration and practice-chip reset, in the shared landscape frame.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.settings, required this.store, this.controller});
  final AppSettings settings;

  /// The real on-device store, so a reset changes your saved chips.
  final KeyValueStore store;
  final PracticeController? controller;

  @override
  Widget build(BuildContext context) {
    return TpScaffold(
      title: 'Settings',
      child: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 16),
          child: Center(
            child: TpPanel(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SwitchListTile(
                    key: const ValueKey('music-switch'),
                    title: const Text('Music', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Original background music loop', style: TextStyle(color: TpColors.muted)),
                    value: settings.music,
                    onChanged: (v) => settings.setMusic(v),
                  ),
                  _VolumeRow(
                    key: const ValueKey('music-volume'),
                    label: 'Music volume',
                    icon: Icons.music_note,
                    value: settings.musicVolume,
                    enabled: settings.music,
                    onChanged: (v) => settings.setMusicVolume(v),
                  ),
                  SwitchListTile(
                    key: const ValueKey('sfx-switch'),
                    title: const Text('Sound effects', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Cards, chips, Side Show, turn and win sounds', style: TextStyle(color: TpColors.muted)),
                    value: settings.sound,
                    onChanged: (v) => settings.setSound(v),
                  ),
                  _VolumeRow(
                    key: const ValueKey('sfx-volume'),
                    label: 'Effects volume',
                    icon: Icons.volume_up,
                    value: settings.sfxVolume,
                    enabled: settings.sound,
                    onChanged: (v) => settings.setSfxVolume(v),
                    onChangeEnd: (_) => settings.play(Sfx.chaal),
                  ),
                  SwitchListTile(
                    title: const Text('Vibration', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Short tap on your turn and when you win', style: TextStyle(color: TpColors.muted)),
                    value: settings.vibration,
                    onChanged: (v) => settings.setVibration(v),
                  ),
                  const Divider(height: 28, color: Color(0x44FFD166)),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Practice chips',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: TpColors.gold),
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Virtual chips with no money value. They cannot be bought, withdrawn or exchanged.',
                      style: TextStyle(color: TpColors.muted),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: TpButtonLike(
                      label: 'Reset chips to ${PracticeChips.startingBalance}',
                      color: TpColors.danger,
                      onTap: () => _confirmReset(context),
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
      final chips = await PracticeChips.load(store);
      await chips.reset();
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Practice chips reset.')));
    }
  }
}

/// A plain coloured button used inside panels.
class TpButtonLike extends StatelessWidget {
  const TpButtonLike({super.key, required this.label, required this.color, required this.onTap});
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
      onPressed: onTap,
      child: Text(label),
    );
  }
}

/// A labelled volume slider with the value in percent.
class _VolumeRow extends StatelessWidget {
  const _VolumeRow({
    super.key,
    required this.label,
    required this.icon,
    required this.value,
    required this.enabled,
    required this.onChanged,
    this.onChangeEnd,
  });
  final String label;
  final IconData icon;
  final double value;
  final bool enabled;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 8),
      child: Row(
        children: [
          Icon(icon, size: 20, color: enabled ? TpColors.gold : TpColors.muted),
          const SizedBox(width: 10),
          SizedBox(
            width: 120,
            child: Text(label, style: TextStyle(color: enabled ? Colors.white : TpColors.muted)),
          ),
          Expanded(
            child: Slider(
              value: value,
              divisions: 20,
              label: '${(value * 100).round()}%',
              activeColor: TpColors.gold,
              onChanged: enabled ? onChanged : null,
              onChangeEnd: onChangeEnd,
            ),
          ),
          SizedBox(
            width: 44,
            child: Text(
              '${(value * 100).round()}%',
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
