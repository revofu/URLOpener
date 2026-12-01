import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'browser_tabs.dart';
import 'items_config.dart';
import 'link_item.dart';
import 'url_history.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key, this.itemsLoader = loadItems});

  /// Item list loader (replaceable in tests)
  final Future<LoadedItems> Function() itemsLoader;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'URLOpener', // web tab title / Android recent apps list
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: ButtonListScreen(itemsLoader: itemsLoader),
    );
  }
}

class ButtonListScreen extends StatefulWidget {
  const ButtonListScreen({super.key, this.itemsLoader = loadItems});

  final Future<LoadedItems> Function() itemsLoader;

  @override
  State<ButtonListScreen> createState() => _ButtonListScreenState();
}

class _ButtonListScreenState extends State<ButtonListScreen> {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  // Item list (external CSV first, otherwise bundled assets/items.csv)
  late Future<LoadedItems> _itemsFuture = widget.itemsLoader();
  LoadedItems? _loaded;

  // Reload the CSV when returning to the window so edits apply immediately
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: _reloadItems,
  );

  // Input history (stored on the device)
  UrlHistory? _history;
  List<String> _historyEntries = const [];

  @override
  void initState() {
    super.initState();
    _lifecycle; // register the listener
    UrlHistory.load().then((h) {
      if (!mounted) return;
      setState(() {
        _history = h;
        _historyEntries = h.entries;
        // Prefill with the most recently used value
        if (_textController.text.isEmpty && _historyEntries.isNotEmpty) {
          _textController.text = _historyEntries.first;
        }
      });
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _textController.dispose(); // prevent memory leaks
    _focusNode.dispose();
    super.dispose();
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _reloadItems() {
    if (!mounted) return;
    setState(() => _itemsFuture = widget.itemsLoader());
  }

  /// Opens the user settings CSV (creating it if missing) in the default editor
  Future<void> _editItemsFile() async {
    try {
      final current = _loaded;
      final path = await ensureUserItemsFile(
        seedFrom: current?.kind == ItemsSourceKind.user ? null : current?.path,
      );
      if (path == null) return;
      final ok = await launchUrl(Uri.file(path));
      if (!ok && mounted) _showMessage('Could not open the editor: $path');
      // Reload so a newly created file takes effect right away
      _reloadItems();
      if (mounted) _showMessage('Changes are applied automatically when you return to this window after editing.\n$path');
    } catch (e) {
      if (mounted) _showMessage('Could not open the settings file: $e');
    }
  }

  /// Opens the settings folder in the file manager
  Future<void> _openItemsFolder() async {
    final path = await ensureUserItemsFile(seedFrom: _loaded?.path);
    if (path == null) return;
    final ok = await launchUrl(Uri.directory(File(path).parent.path));
    if (!ok && mounted) _showMessage('Could not open the folder: ${File(path).parent.path}');
  }

  Future<void> _saveToHistory(String value) async {
    final h = _history;
    if (h == null) return;
    await h.add(value);
    if (mounted) setState(() => _historyEntries = h.entries);
  }

  Future<void> _removeFromHistory(String value) async {
    final h = _history;
    if (h == null) return;
    await h.remove(value);
    if (mounted) setState(() => _historyEntries = h.entries);
  }

  Future<void> _clearHistory() async {
    final h = _history;
    if (h == null) return;
    await h.clear();
    if (mounted) setState(() => _historyEntries = h.entries);
  }

  Future<void> _openUrl(LinkItem item) async {
    final host = _textController.text.trim();
    // Fixed-IP items can be opened even without input at the top
    if (!item.hasFixedHost && host.isEmpty) {
      _showMessage('Please enter a URL at the top.');
      _focusNode.requestFocus();
      return;
    }
    final uri = item.buildUri(host);
    // Only hosts typed by the user are saved to history
    if (!item.hasFixedHost) await _saveToHistory(host);

    // Desktop: focus the tab if already open, otherwise open a new tab
    final tabs = BrowserTabs.instance;
    if (tabs != null) {
      try {
        await tabs.openOrFocus(uri);
        return;
      } catch (e) {
        debugPrint('Browser tab control failed, falling back to default launch: $e');
      }
    }

    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Failed to open URL: $e');
    }
    if (!ok && mounted) _showMessage('Could not open URL: $uri');
  }

  /// Shows the full history (select / delete one / clear all)
  Future<void> _showHistorySheet() async {
    _focusNode.unfocus();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          if (_historyEntries.isEmpty) {
            return const SizedBox(
              height: 160,
              child: Center(child: Text('No saved history.')),
            );
          }
          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: const Text(
                    'Input History',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  trailing: TextButton.icon(
                    icon: const Icon(Icons.delete_sweep),
                    label: const Text('Clear All'),
                    onPressed: () async {
                      await _clearHistory();
                      setSheetState(() {});
                    },
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final entry in _historyEntries)
                        ListTile(
                          leading: const Icon(Icons.history),
                          title: Text(entry),
                          onTap: () {
                            _textController.text = entry;
                            Navigator.pop(sheetContext);
                          },
                          trailing: IconButton(
                            icon: const Icon(Icons.close),
                            tooltip: 'Delete',
                            onPressed: () async {
                              await _removeFromHistory(entry);
                              setSheetState(() {});
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Top URL field: history autocomplete while typing + history button
  Widget _buildUrlField() {
    return RawAutocomplete<String>(
      textEditingController: _textController,
      focusNode: _focusNode,
      optionsBuilder: (value) {
        final q = value.text.trim().toLowerCase();
        return _historyEntries
            .where((e) => q.isEmpty || e.toLowerCase().contains(q))
            .where((e) => e != value.text);
      },
      onSelected: (value) => _textController.text = value,
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
        return TextField(
          controller: controller,
          focusNode: focusNode,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: 'URL (host)',
            hintText: 'e.g. 192.168.0.10 or example.com',
            helperText: 'Opens as http://<input>:<port>',
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.public),
            suffixIcon: IconButton(
              icon: const Icon(Icons.history),
              tooltip: 'History',
              onPressed: _showHistorySheet,
            ),
          ),
          onSubmitted: (value) {
            onFieldSubmitted();
            _saveToHistory(value);
          },
        );
      },
      optionsViewBuilder: (context, onSelected, options) {
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: 240,
                maxWidth: MediaQuery.sizeOf(context).width - 24,
              ),
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                children: [
                  for (final option in options)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.history, size: 20),
                      title: Text(option),
                      onTap: () => onSelected(option),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('URLOpener'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Reload list',
            onPressed: _reloadItems,
          ),
          if (supportsExternalItems) ...[
            IconButton(
              icon: const Icon(Icons.edit_note),
              tooltip: 'Edit list (CSV)',
              onPressed: _editItemsFile,
            ),
            IconButton(
              icon: const Icon(Icons.folder_open),
              tooltip: 'Open settings folder',
              onPressed: _openItemsFolder,
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          // 1. Top URL input area
          Padding(padding: const EdgeInsets.all(12.0), child: _buildUrlField()),
          // 2. Bottom list area (CSV: title, host, port)
          Expanded(
            child: FutureBuilder<LoadedItems>(
              future: _itemsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  // Keep the previous list while reloading to avoid flicker
                  if (_loaded == null) {
                    return const Center(child: CircularProgressIndicator());
                  }
                } else if (snapshot.hasError) {
                  return _buildLoadError(snapshot.error!);
                } else {
                  _loaded = snapshot.data;
                }
                final loaded = _loaded!;
                final items = loaded.items;
                if (items.isEmpty) {
                  return Column(
                    children: [
                      _buildSourceInfo(loaded),
                      const Expanded(child: Center(child: Text('No items.'))),
                    ],
                  );
                }
                // Update the preview URL in subtitles when the input changes
                return ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _textController,
                  builder: (context, value, _) {
                    final host = value.text.trim();
                    return Column(
                      children: [
                        _buildSourceInfo(loaded),
                        Expanded(
                          child: ListView.builder(
                            itemCount: items.length,
                            itemBuilder: (context, index) {
                              final item = items[index];
                              return Card(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                child: ListTile(
                                  leading: CircleAvatar(
                                    child: Icon(
                                      item.hasFixedHost
                                          ? Icons
                                                .push_pin // fixed IP
                                          : Icons.link,
                                    ), // uses input
                                  ),
                                  title: Text(item.title),
                                  subtitle: Text(
                                    !item.hasFixedHost && host.isEmpty
                                        ? 'Port ${item.port ?? '-'}'
                                        : item.buildUri(host).toString(),
                                  ),
                                  trailing: ElevatedButton(
                                    onPressed: () => _openUrl(item),
                                    child: const Text('Open'),
                                  ),
                                  onTap: () => _openUrl(item),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Shows where the current list was loaded from
  Widget _buildSourceInfo(LoadedItems loaded) {
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Row(
        children: [
          Icon(Icons.description_outlined, size: 14, color: style?.color),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              loaded.path == null
                  ? loaded.label
                  : '${loaded.label}: ${loaded.path}',
              style: style,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  /// CSV load error view (path + edit/reload buttons)
  Widget _buildLoadError(Object error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 40, color: Colors.red),
            const SizedBox(height: 8),
            const Text(
              'Failed to load the list (CSV).',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            SelectableText('$error', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reload'),
                  onPressed: _reloadItems,
                ),
                if (error is ItemsLoadException)
                  FilledButton.icon(
                    icon: const Icon(Icons.edit_note),
                    label: const Text('Open file'),
                    onPressed: () => launchUrl(Uri.file(error.path)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
