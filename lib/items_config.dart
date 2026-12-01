import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'link_item.dart';

/// Where the items CSV was loaded from
enum ItemsSourceKind {
  /// File specified by the URLOPENER_ITEMS_CSV environment variable
  env,

  /// User settings folder (~/.config/URLOpener/items.csv, %APPDATA%\URLOpener\items.csv)
  user,

  /// items.csv next to the executable (for admins to ship with the distribution)
  appDir,

  /// Default list bundled with the app (assets/items.csv)
  bundled,
}

class LoadedItems {
  const LoadedItems(this.items, this.kind, this.path);

  final List<LinkItem> items;
  final ItemsSourceKind kind;

  /// External file path (null for the bundled list)
  final String? path;

  String get label => switch (kind) {
    ItemsSourceKind.env => 'Environment variable file',
    ItemsSourceKind.user => 'User settings file',
    ItemsSourceKind.appDir => 'App folder file',
    ItemsSourceKind.bundled => 'Built-in default list',
  };
}

/// Thrown when reading an external CSV file fails (so the path can be shown)
class ItemsLoadException implements Exception {
  const ItemsLoadException(this.path, this.cause);

  final String path;
  final Object cause;

  @override
  String toString() => '$path\n$cause';
}

const _appName = 'URLOpener';
const _fileName = 'items.csv';
const bundledItemsAsset = 'assets/items.csv';

/// Whether the platform supports external settings files (desktop only)
bool get supportsExternalItems =>
    !kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS);

/// Per-user settings file path
String? userItemsPath() {
  if (!supportsExternalItems) return null;
  final env = Platform.environment;
  if (Platform.isWindows) {
    final base = env['APPDATA'];
    return base == null ? null : '$base\\$_appName\\$_fileName';
  }
  final home = env['HOME'];
  if (home == null) return null;
  if (Platform.isMacOS) {
    return '$home/Library/Application Support/$_appName/$_fileName';
  }
  final config = env['XDG_CONFIG_HOME'] ?? '$home/.config';
  return '$config/$_appName/$_fileName';
}

/// Path of items.csv next to the executable
String? appDirItemsPath() {
  if (!supportsExternalItems) return null;
  try {
    return '${File(Platform.resolvedExecutable).parent.path}'
        '${Platform.pathSeparator}$_fileName';
  } catch (_) {
    return null;
  }
}

/// Candidate paths in priority order
List<(ItemsSourceKind, String)> externalCandidates() {
  if (!supportsExternalItems) return const [];
  final envPath = Platform.environment['URLOPENER_ITEMS_CSV'];
  return [
    if (envPath != null && envPath.trim().isNotEmpty)
      (ItemsSourceKind.env, envPath.trim()),
    if (userItemsPath() case final p?) (ItemsSourceKind.user, p),
    if (appDirItemsPath() case final p?) (ItemsSourceKind.appDir, p),
  ];
}

/// Loads the item list.
/// Priority: URLOPENER_ITEMS_CSV -> user settings file -> executable folder -> bundled list.
/// If an external file exists but is malformed, it is not silently skipped;
/// an [ItemsLoadException] is thrown so the user can fix it.
Future<LoadedItems> loadItems({
  List<(ItemsSourceKind, String)>? candidates,
}) async {
  for (final (kind, path) in candidates ?? externalCandidates()) {
    final file = File(path);
    if (!await file.exists()) continue;
    try {
      final String text;
      try {
        text = utf8.decode(await file.readAsBytes());
      } on FormatException {
        throw const FormatException(
          'The file is not UTF-8 encoded. In Excel, save it as "CSV UTF-8 (Comma delimited)".',
        );
      }
      final items = parseLinkItems(text);
      return LoadedItems(items, kind, path);
    } catch (e) {
      throw ItemsLoadException(path, e);
    }
  }
  final raw = await rootBundle.loadString(bundledItemsAsset);
  return LoadedItems(parseLinkItems(raw), ItemsSourceKind.bundled, null);
}

/// Creates the user settings file if missing and returns its path.
/// Its contents are copied from [seedFrom] (the external file currently in use) if present, otherwise from the bundled list.
Future<String?> ensureUserItemsFile({String? seedFrom}) async {
  final path = userItemsPath();
  if (path == null) return null;
  final file = File(path);
  if (!await file.exists()) {
    await file.parent.create(recursive: true);
    final seed = seedFrom != null && await File(seedFrom).exists()
        ? await File(seedFrom).readAsString()
        : await rootBundle.loadString(bundledItemsAsset);
    await file.writeAsString(seed);
  }
  return path;
}
