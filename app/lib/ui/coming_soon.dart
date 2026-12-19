import 'package:material_ui/material_ui.dart' hide Card, Table;

import 'theme.dart';

/// Tells the player a lobby feature is not available yet. Nothing is opened or sent: the app stays offline.
Future<void> showComingSoon(BuildContext context, String feature) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: TpColors.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: TpColors.goldDeep, width: 1.5),
      ),
      title: Row(
        children: [
          const Icon(Icons.lock_clock_rounded, color: TpColors.goldBright),
          const SizedBox(width: 10),
          Flexible(child: Text(feature, style: tpDisplay(22))),
        ],
      ),
      content: const Text(
        'Coming soon. Teen Patti Offline works without internet or an account, '
        'so this feature is not available yet. Classic Teen Patti against bots is ready to play.',
        style: TextStyle(color: TpColors.text, height: 1.35),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK'))],
    ),
  );
}
