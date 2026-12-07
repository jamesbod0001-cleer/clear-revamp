/// Only a path inside this app may be used as a redirect target. Anything from a link or a
/// notification that looks like another site or scheme is ignored.
String? safeInternalPath(String? path) {
  if (path == null || path.isEmpty) return null;
  if (!path.startsWith('/') || path.startsWith('//') || path.contains('\\') || path.contains('://')) return null;
  return path;
}
