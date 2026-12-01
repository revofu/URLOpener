import 'package:shared_preferences/shared_preferences.dart';

/// Stores and manages the history of entered URLs (hosts) on the device
class UrlHistory {
  static const _key = 'url_history';
  static const maxEntries = 20;

  final SharedPreferences _prefs;
  UrlHistory._(this._prefs);

  static Future<UrlHistory> load() async =>
      UrlHistory._(await SharedPreferences.getInstance());

  /// Most recently used first
  List<String> get entries => _prefs.getStringList(_key) ?? const [];

  /// Adds an entry: removes duplicates and moves it to the front
  Future<void> add(String value) async {
    final v = value.trim();
    if (v.isEmpty) return;
    final list = [v, ...entries.where((e) => e != v)];
    await _prefs.setStringList(_key, list.take(maxEntries).toList());
  }

  Future<void> remove(String value) =>
      _prefs.setStringList(_key, entries.where((e) => e != value).toList());

  Future<void> clear() => _prefs.remove(_key);
}
