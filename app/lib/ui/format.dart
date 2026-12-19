/// Chip amounts as players read them. Exact integers stay in the game state; only the display is compacted.
///
/// Below one lakh the full number is shown with thousands separators (4,800 · 45,200); from one lakh up it is
/// shown in lakhs (2.50 L) and from one crore in crores (1.20 Cr). Chips are virtual, so no currency sign is used.
String formatChips(int chips) {
  final sign = chips < 0 ? '-' : '';
  final n = chips.abs();
  if (n >= 10000000) return '$sign${(n / 10000000).toStringAsFixed(2)} Cr';
  if (n >= 100000) return '$sign${(n / 100000).toStringAsFixed(2)} L';
  return '$sign${groupThousands(n)}';
}

/// 1234567 -> 1,234,567. Western grouping keeps small amounts familiar for every player.
String groupThousands(int n) {
  final s = n.abs().toString();
  final out = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
    out.write(s[i]);
  }
  return out.toString();
}
