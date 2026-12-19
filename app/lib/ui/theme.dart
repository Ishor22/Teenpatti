import 'package:material_ui/material_ui.dart' hide Card, Table;

/// Colours and text styles: royal burgundy and plum, brushed gold trim, emerald felt, ruby and ivory accents.
class TpColors {
  static const background = Color(0xFF2A0C1E);
  static const plum = Color(0xFF4A1432);
  static const plumDark = Color(0xFF1C0714);
  static const panel = Color(0xFF3A1028);
  static const emerald = Color(0xFF136F4A);
  static const emeraldDark = Color(0xFF0D4F35);
  static const ruby = Color(0xFFB3172B);
  static const goldBright = Color(0xFFF5D061);
  static const goldDeep = Color(0xFFC8932B);
  static const felt = Color(0xFF8C1217);
  static const feltDark = Color(0xFF4E070B);
  static const gold = Color(0xFFFFD166);
  static const goldDark = Color(0xFFD9911F);
  static const green = Color(0xFF2E9E55);
  static const blue = Color(0xFF2D6BD9);
  static const orange = Color(0xFFF07A1E);
  static const grey = Color(0xFF4A4456);
  static const danger = Color(0xFFB8262D);
  static const allIn = Color(0xFF8E3FC2);
  static const sideShow = Color(0xFF16808C);
  static const text = Color(0xFFF7F1E6);
  static const muted = Color(0xFFBFB3C9);
  static const cardRed = Color(0xFFB0141C);
  static const cardBlack = Color(0xFF22222C);
}

/// Display type for titles (TEEN PATTI, mode names): Cinzel, a classical serif bundled with the app.
TextStyle tpDisplay(double size, {Color color = TpColors.goldBright, FontWeight weight = FontWeight.w900, double spacing = 1.5}) => TextStyle(
  fontFamily: 'Cinzel',
  fontSize: size,
  fontWeight: weight,
  letterSpacing: spacing,
  height: 1.05,
  color: color,
  shadows: const [Shadow(blurRadius: 10, color: Color(0xAA000000), offset: Offset(0, 2))],
);

/// Figures in chips, pots and boots use tabular digits so balances never jitter while they change.
const tabularFigures = [FontFeature.tabularFigures()];

/// Brushed gold gradient used for frames, the PLAY button and the Chaal button.
const goldGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFFFFF0B8), Color(0xFFF5D061), Color(0xFFC8932B), Color(0xFFE9B949)],
  stops: [0, 0.35, 0.75, 1],
);

/// A rounded box with a gold frame around a burgundy (or custom) fill, like the lobby cards and table HUD.
class GoldFrame extends StatelessWidget {
  const GoldFrame({
    super.key,
    required this.child,
    this.radius = 14,
    this.thickness = 2,
    this.fill,
    this.padding = EdgeInsets.zero,
    this.glow = false,
  });
  final Widget child;
  final double radius;
  final double thickness;
  final Gradient? fill;
  final EdgeInsets padding;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: goldGradient,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          const BoxShadow(color: Color(0x99000000), blurRadius: 10, offset: Offset(0, 4)),
          if (glow) const BoxShadow(color: Color(0x88F5D061), blurRadius: 18),
        ],
      ),
      padding: EdgeInsets.all(thickness),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius - thickness),
          gradient:
              fill ?? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF5A1838), Color(0xFF2A0C1E)]),
        ),
        padding: padding,
        child: child,
      ),
    );
  }
}

/// A small gold practice chip, used in place of a currency sign next to every amount.
class ChipIcon extends StatelessWidget {
  const ChipIcon({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(colors: [Color(0xFFFFF0B8), Color(0xFFE0A030), Color(0xFF9A6418)]),
        border: Border.all(color: const Color(0xFFFFF6D6), width: size * 0.07),
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 2, offset: Offset(0, 1))],
      ),
      child: Center(
        child: Container(
          width: size * 0.5,
          height: size * 0.5,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xCC7A4A0E), width: size * 0.06),
          ),
        ),
      ),
    );
  }
}

ThemeData teenPattiTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: TpColors.background,
    // Roboto is the Android default; naming it keeps the look identical in tests and on every device.
    textTheme: base.textTheme.apply(fontFamily: 'Roboto', bodyColor: TpColors.text, displayColor: TpColors.text),
    colorScheme: base.colorScheme.copyWith(primary: TpColors.gold, secondary: TpColors.gold),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(54),
        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
  );
}

/// Large gold-and-colour button used across the menus.
class TpButton extends StatelessWidget {
  const TpButton({super.key, required this.label, required this.color, required this.onPressed, this.icon});
  final String label;
  final Color color;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        disabledBackgroundColor: TpColors.grey,
        disabledForegroundColor: TpColors.muted,
        minimumSize: const Size.fromHeight(54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
      onPressed: onPressed,
      icon: Icon(icon ?? Icons.circle, size: 18),
      label: Text(label, textAlign: TextAlign.center),
    );
  }
}
