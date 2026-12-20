/// Money and number text for the planner screens and PDFs.

/// "$ 1.234.567" (Chilean pesos: no decimals, dot for thousands) or
/// "US$ 1,234.50".
String money(double clp, {String currency = 'CLP', double usdRate = 950}) {
  if (currency.toUpperCase() == 'USD') {
    final cents = ((usdRate > 0 ? clp / usdRate : clp) * 100).round();
    final a = cents.abs();
    return '${cents < 0 ? '-' : ''}US\$ ${_group(a ~/ 100, ',')}.${(a % 100).toString().padLeft(2, '0')}';
  }
  final v = clp.round();
  return '${v < 0 ? '-' : ''}\$ ${_group(v.abs(), '.')}';
}

/// Number with up to [decimals] decimals, decimal comma when [spanish].
String num2(double v, {int decimals = 2, bool spanish = true}) {
  var s = v.toStringAsFixed(decimals);
  if (s.contains('.')) s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  return spanish ? s.replaceAll('.', ',') : s;
}

String _group(int v, String sep) {
  final s = v.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(sep);
    b.write(s[i]);
  }
  return b.toString();
}
