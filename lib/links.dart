// Links that open the app at a place: bortle://sky/m42 shows the Orion Nebula on the sky
// map. A page about an object can carry one; the name is the short one people use (m42,
// ngc7000, jupiter). A link only ever opens the map and looks the name up – it changes
// nothing and signs nobody in.

/// The object a sky link asks for; an empty name is the map itself. Null for anything that
/// is not a sky link.
String? skyLinkObject(Uri uri) {
  final List<String> parts;
  if (uri.scheme == 'bortle') {
    parts = [if (uri.host.isNotEmpty) uri.host, ...uri.pathSegments];
  } else if (uri.scheme == 'https' && uri.host == 'bortle.eu') {
    parts = uri.pathSegments;
  } else {
    return null;
  }
  final path = [
    for (final p in parts)
      if (p.isNotEmpty) p,
  ];
  if (path.isEmpty || path.length > 2 || path.first != 'sky') return null;
  if (path.length == 1) return '';
  final name = path[1].trim();
  // a name, not a text: letters, digits and what catalogues put between them
  return RegExp(r'^[\p{L}\d][\p{L}\d .+\-_]{0,39}$', unicode: true).hasMatch(name) ? name.replaceAll('_', ' ') : null;
}

/// [skyLinkObject] of what the system handed over, which need not be a proper address.
/// Broken percent-encoding only shows when the path is read, as an ArgumentError or a
/// FormatException.
String? skyLinkObjectOf(String link) {
  try {
    return skyLinkObject(Uri.parse(link));
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}
