/// An item corresponding to one CSV row (title,host,port)
class LinkItem {
  final String title;

  /// Fixed host (IP). If empty, the top input is used as the host
  final String? host;
  final int? port; // If empty, connect without a port (http default 80)

  const LinkItem({required this.title, this.host, this.port});

  /// Whether this is a fixed-IP item (always connects to the same address regardless of input)
  bool get hasFixedHost => host != null && host!.trim().isNotEmpty;

  /// Resolves the host to connect to: fixed host first, otherwise the input
  String effectiveHost(String inputHost) => hasFixedHost ? host! : inputHost;

  /// Builds a `http://host:port` Uri ([inputHost] is ignored if a fixed host is set)
  Uri buildUri(String inputHost) {
    final h = normalizeHost(effectiveHost(inputHost));
    return Uri.parse('http://$h${port != null ? ':$port' : ''}');
  }
}

/// Strips a user-added http:// / https:// prefix and trailing /
String normalizeHost(String host) => host
    .trim()
    .replaceFirst(RegExp(r'^https?://', caseSensitive: false), '')
    .replaceFirst(RegExp(r'/+$'), '');

/// Parses a CSV string (first row is the header: title,host,port — host column is optional)
List<LinkItem> parseLinkItems(String csv) {
  final rows = _parseCsv(csv);
  if (rows.isEmpty) return [];

  final header = rows.first.map((h) => h.trim().toLowerCase()).toList();
  final titleIdx = header.indexOf('title');
  final hostIdx = header.indexOf('host');
  final portIdx = header.indexOf('port');
  if (titleIdx < 0) {
    throw const FormatException('The CSV header must contain a title column.');
  }

  String cell(List<String> row, int i) =>
      (i >= 0 && i < row.length) ? row[i].trim() : '';

  final items = <LinkItem>[];
  for (final row in rows.skip(1)) {
    final title = cell(row, titleIdx);
    final hostText = cell(row, hostIdx);
    final portText = cell(row, portIdx);
    if (title.isEmpty && hostText.isEmpty && portText.isEmpty) {
      continue; // skip empty rows
    }
    items.add(
      LinkItem(
        title: title,
        host: hostText.isEmpty ? null : hostText,
        port: portText.isEmpty ? null : int.tryParse(portText),
      ),
    );
  }
  return items;
}

/// Simple CSV parser supporting quotes ("...") and escapes ("")
List<List<String>> _parseCsv(String input) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;

  void endField() {
    row.add(field.toString());
    field.clear();
  }

  void endRow() {
    endField();
    if (!(row.length == 1 && row.first.isEmpty)) rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < input.length; i++) {
    final c = input[i];
    if (inQuotes) {
      if (c == '"') {
        if (i + 1 < input.length && input[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        field.write(c);
      }
    } else if (c == '"') {
      inQuotes = true;
    } else if (c == ',') {
      endField();
    } else if (c == '\n') {
      endRow();
    } else if (c != '\r' && c != '\uFEFF') {
      field.write(c);
    }
  }
  if (field.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}
