bool matchesMusicSearch(
  String query, {
  required String title,
  required String artist,
  required String album,
}) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return true;
  final terms = normalized.split(RegExp(r'\s+'));
  final searchable = '$title $artist $album'.toLowerCase();
  return terms.every((term) => searchable.contains(term));
}
