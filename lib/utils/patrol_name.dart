/// A patrol's name with "Patrol" after it ("Fox" becomes "Fox Patrol"),
/// unless the name already says patrol, so "Duck Patrol" and "No patrol"
/// never become "Duck Patrol Patrol" or "No patrol Patrol".
String patrolTitle(String name) {
  final trimmed = name.trim();
  if (RegExp(r'\bpatrol\b', caseSensitive: false).hasMatch(trimmed)) {
    return trimmed;
  }
  return '$trimmed Patrol';
}
