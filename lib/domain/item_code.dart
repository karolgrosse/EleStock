/// What is printed in the QR label on a box, and how to read it back.
///
/// A label holds a link, not just the id, so that another app's QR code is
/// not mistaken for an item, and so that the same link can later open the
/// app directly (`/items/:id`).
const itemCodeScheme = 'elestock';

/// The text encoded in the QR label of [itemId]:
/// `elestock://items/<id>`.
String itemCodeFor(String itemId) =>
    Uri(scheme: itemCodeScheme, host: 'items', path: '/$itemId').toString();

/// The item id in a scanned or typed code, or `null` if it is not one.
///
/// Accepts a plain id (`dt-crimp-16`), a label link
/// (`elestock://items/dt-crimp-16`) or a web link that contains
/// `/items/<id>` (`https://…/items/dt-crimp-16`).
String? itemIdFromCode(String raw) {
  final code = raw.trim();
  if (code.isEmpty) return null;
  final uri = Uri.tryParse(code);
  if (uri != null && uri.hasScheme) {
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    // elestock://items/<id> parses "items" as the host.
    if (uri.host == 'items' && segments.length == 1) return segments.first;
    final i = segments.indexOf('items');
    if (i != -1 && i + 1 < segments.length) return segments[i + 1];
    return null;
  }
  // A plain id never contains spaces; anything else is not one of ours.
  return code.contains(RegExp(r'\s')) ? null : code;
}
