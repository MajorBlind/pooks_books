// Returns true when latest is a higher version than current.
// Accepts an optional "v" prefix and ignores build numbers (e.g. "v1.0.2+3").
bool isNewerVersion(String latest, String current) {
  final latestParts = _versionParts(latest);
  final currentParts = _versionParts(current);

  for (var i = 0; i < latestParts.length || i < currentParts.length; i++) {
    final l = i < latestParts.length ? latestParts[i] : 0;
    final c = i < currentParts.length ? currentParts[i] : 0;
    if (l != c) return l > c;
  }
  return false;
}

List<int> _versionParts(String version) {
  return version
      .trim()
      .replaceFirst(RegExp('^v'), '')
      .split(RegExp(r'[+-]'))
      .first
      .split('.')
      .map((part) => int.tryParse(part) ?? 0)
      .toList();
}
