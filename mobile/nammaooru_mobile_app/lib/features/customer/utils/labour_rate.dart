/// Turns a labour post's rate columns into the short strings the cards show.
/// Workers quote per day, per hour, or both; [rateInfo] is any extra wording
/// ("Negotiable", "₹2000 per job").
class LabourRate {
  static String _amount(dynamic v) {
    final d = double.tryParse(v?.toString() ?? '');
    if (d == null || d <= 0) return '';
    return d == d.roundToDouble() ? d.round().toString() : d.toStringAsFixed(2);
  }

  /// e.g. ["₹800/day", "₹150/hr", "Negotiable"]
  static List<String> parts(Map<String, dynamic> post) {
    final out = <String>[];
    final day = _amount(post['ratePerDay']);
    final hour = _amount(post['ratePerHour']);
    if (day.isNotEmpty) out.add('₹$day/day');
    if (hour.isNotEmpty) out.add('₹$hour/hr');
    final note = post['rateInfo']?.toString().trim() ?? '';
    if (note.isNotEmpty) out.add(note);
    return out;
  }

  /// e.g. "₹800/day · ₹150/hr", or "" when nothing was quoted.
  static String summary(Map<String, dynamic> post) => parts(post).join(' · ');
}

/// Experience is stored as whatever was typed; new posts send just the number
/// but old ones hold "27 years", "10+ yrs", "5". Pull the number out and
/// phrase it one way everywhere.
class LabourExperience {
  static int? years(dynamic raw) {
    final m = RegExp(r'\d+').firstMatch(raw?.toString() ?? '');
    return m == null ? null : int.tryParse(m.group(0)!);
  }

  /// "27 years" / "27 ஆண்டுகள்"; "1 year"; or the raw text when no number.
  static String text(dynamic raw, {bool tamil = false}) {
    final s = raw?.toString().trim() ?? '';
    if (s.isEmpty) return '';
    final y = years(s);
    if (y == null) return s;
    if (tamil) return '$y ஆண்டுகள்';
    return y == 1 ? '1 year' : '$y years';
  }

  /// Short form for cards: "27 yrs exp".
  static String short(dynamic raw) {
    final s = raw?.toString().trim() ?? '';
    if (s.isEmpty) return '';
    final y = years(s);
    return y == null ? s : '$y yrs exp';
  }
}
