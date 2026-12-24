/// Whether [n] is a Turkish identity number: eleven digits whose last two
/// check out. A mistyped digit does not.
bool isIdentityNumber(String n) {
  if (!RegExp(r'^[1-9]\d{10}$').hasMatch(n)) return false;
  final d = [for (final c in n.codeUnits) c - 48];
  final odd = d[0] + d[2] + d[4] + d[6] + d[8];
  final even = d[1] + d[3] + d[5] + d[7];
  if ((odd * 7 - even) % 10 != d[9]) return false;
  return d.take(10).reduce((a, b) => a + b) % 10 == d[10];
}
