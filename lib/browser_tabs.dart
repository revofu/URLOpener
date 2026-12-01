import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// On desktop (Linux/Windows/macOS), launches a Chromium-based browser (Chrome/Edge/Chromium)
/// with a remote debugging port, queries its tab list, and
/// "focuses the tab if the URL is already open, otherwise opens a new tab".
///
/// Remote debugging is not allowed on the default profile, so an app-specific profile directory is used.
class BrowserTabs {
  BrowserTabs._(this._executable, this._profileDir);

  /// Debugging port (bound to 127.0.0.1 only)
  static const int port = 9333;

  /// Extra platform-specific launch arguments.
  /// Linux: disable GPU acceleration + force X11 (Xwayland) to avoid windows not showing or rendering broken on some setups
  static List<String> get extraArgs => Platform.isLinux
      ? const ['--disable-gpu', '--ozone-platform=x11']
      : const [];

  final String _executable;
  final String _profileDir;

  /// Serialized so repeated clicks don't launch the browser multiple times
  Future<void> _queue = Future.value();

  static BrowserTabs? _instance;
  static bool _resolved = false;

  /// Instance if available, otherwise null (web/mobile, or no browser installed)
  static BrowserTabs? get instance {
    if (_resolved) return _instance;
    _resolved = true;
    if (kIsWeb ||
        !(Platform.isLinux || Platform.isWindows || Platform.isMacOS)) {
      return null;
    }
    final exe = _findBrowser();
    final profile = _profilePath();
    if (exe == null || profile == null) return null;
    return _instance = BrowserTabs._(exe, profile);
  }

  /// Activates a tab with the same address (scheme+host+port) as [uri], or opens a new tab.
  /// Returns: true = focused an existing tab, false = opened a new one
  Future<bool> openOrFocus(Uri uri) {
    final result = _queue.then((_) => _openOrFocus(uri));
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<bool> _openOrFocus(Uri uri) async {
    final tabs = await _listTabs();
    if (tabs == null) {
      // Browser (dedicated profile) is not running -> launch it with the URL
      await _launch(uri);
      return false;
    }

    for (final tab in tabs) {
      if (tab['type'] != 'page') continue;
      final tabUri = Uri.tryParse(tab['url'] as String? ?? '');
      if (tabUri != null && _sameOrigin(tabUri, uri)) {
        await _request('GET', '/json/activate/${tab['id']}');
        return true;
      }
    }

    // Not found: create a new tab and activate it
    final body = await _request('PUT', '/json/new?${uri.toString()}');
    final id = (jsonDecode(body) as Map<String, dynamic>)['id'];
    if (id != null) await _request('GET', '/json/activate/$id');
    return false;
  }

  /// Treated as the same service if scheme, host and port match (path ignored since it may have changed within the tab)
  static bool _sameOrigin(Uri a, Uri b) =>
      a.scheme == b.scheme &&
      a.host.toLowerCase() == b.host.toLowerCase() &&
      a.port == b.port;

  Future<List<Map<String, dynamic>>?> _listTabs() async {
    try {
      final body = await _request(
        'GET',
        '/json/list',
        timeout: const Duration(milliseconds: 800),
      );
      return (jsonDecode(body) as List).cast<Map<String, dynamic>>();
    } catch (_) {
      return null;
    }
  }

  Future<void> _launch(Uri uri) async {
    await Directory(_profileDir).create(recursive: true);
    await Process.start(_executable, [
      '--remote-debugging-port=$port',
      '--remote-allow-origins=http://127.0.0.1:$port',
      '--user-data-dir=$_profileDir',
      '--no-first-run',
      '--no-default-browser-check',
      ...extraArgs,
      uri.toString(),
    ], mode: ProcessStartMode.detached);
    // Wait until the debugging port is open (prevents duplicate launches on the next click)
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (DateTime.now().isBefore(deadline)) {
      if (await _listTabs() != null) return;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  Future<String> _request(
    String method,
    String path, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client
          .openUrl(method, Uri.parse('http://127.0.0.1:$port$path'))
          .timeout(timeout);
      final res = await req.close().timeout(timeout);
      final body = await res.transform(utf8.decoder).join().timeout(timeout);
      if (res.statusCode >= 400) {
        throw HttpException('CDP ${res.statusCode}: $body');
      }
      return body;
    } finally {
      client.close(force: true);
    }
  }

  static String? _profilePath() {
    final env = Platform.environment;
    const name = 'URLOpener';
    if (Platform.isWindows) {
      final base = env['LOCALAPPDATA'] ?? env['APPDATA'];
      return base == null ? null : '$base\\$name\\browser-profile';
    }
    final home = env['HOME'];
    if (home == null) return null;
    if (Platform.isMacOS) {
      return '$home/Library/Application Support/$name/browser-profile';
    }
    final config = env['XDG_CONFIG_HOME'] ?? '$home/.config';
    return '$config/$name/browser-profile';
  }

  static String? _findBrowser() {
    final env = Platform.environment;
    final candidates = <String>[];
    if (Platform.isWindows) {
      for (final base in [
        env['ProgramFiles'],
        env['ProgramFiles(x86)'],
        env['LOCALAPPDATA'],
      ]) {
        if (base == null) continue;
        candidates
          ..add('$base\\Google\\Chrome\\Application\\chrome.exe')
          ..add('$base\\Microsoft\\Edge\\Application\\msedge.exe');
      }
    } else if (Platform.isMacOS) {
      candidates.addAll([
        '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
        '/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge',
        '/Applications/Chromium.app/Contents/MacOS/Chromium',
      ]);
    } else {
      final dirs = (env['PATH'] ?? '/usr/bin:/usr/local/bin').split(':');
      for (final bin in [
        'google-chrome',
        'google-chrome-stable',
        'chromium',
        'chromium-browser',
        'microsoft-edge',
        'microsoft-edge-stable',
      ]) {
        for (final d in dirs) {
          if (d.isNotEmpty) candidates.add('$d/$bin');
        }
      }
    }
    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    return null;
  }
}
