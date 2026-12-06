import 'package:material_ui/material_ui.dart' hide Card, Table;

/// Colours and text styles. Original palette: deep red felt, gold trim, dark plum background.
class TpColors {
  static const background = Color(0xFF120A18);
  static const panel = Color(0xFF1F1330);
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
