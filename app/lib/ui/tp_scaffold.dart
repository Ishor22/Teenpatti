import 'package:material_ui/material_ui.dart' hide Card, Table;

import 'theme.dart';
import 'table_painters.dart';

/// The shared frame for every non-table screen: dark purple room, gold title bar and a centred, landscape-friendly body.
class TpScaffold extends StatelessWidget {
  const TpScaffold({super.key, required this.title, required this.child, this.actions = const [], this.maxContentWidth = 820});
  final String title;
  final Widget child;
  final List<Widget> actions;
  final double maxContentWidth;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: TpColors.background,
      body: Stack(
        children: [
          const Positioned.fill(child: CustomPaint(painter: RoomPainter())),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 12, 0),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Back',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_rounded, color: TpColors.text),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        title.toUpperCase(),
                        style: const TextStyle(color: TpColors.gold, fontWeight: FontWeight.w900, letterSpacing: 2.5, fontSize: 20),
                      ),
                      const Spacer(),
                      ...actions,
                    ],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxContentWidth),
                      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: child),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A rounded panel used to group settings and text on the dark room background.
class TpPanel extends StatelessWidget {
  const TpPanel({super.key, required this.child, this.padding = const EdgeInsets.all(18)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: TpColors.panel.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x66FFD166)),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 16, offset: Offset(0, 6))],
      ),
      // A transparent Material keeps list-tile ink and highlights visible inside the coloured panel.
      child: Material(
        type: MaterialType.transparency,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
