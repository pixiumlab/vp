import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class BrowserEntry {
  final String title;
  final String url;
  final int savedAt;

  const BrowserEntry({required this.title, required this.url, required this.savedAt});

  Map<String, dynamic> toJson() => {'title': title, 'url': url, 'savedAt': savedAt};

  factory BrowserEntry.fromJson(Map<String, dynamic> json) {
    return BrowserEntry(
      title: (json['title'] ?? '').toString(),
      url: (json['url'] ?? '').toString(),
      savedAt: json['savedAt'] is int ? json['savedAt'] as int : 0,
    );
  }
}

class BrowserStore {
  static const _historyKey = 'browser_history';
  static const _bookmarkKey = 'browser_bookmarks';

  static Future<List<BrowserEntry>> history() => _read(_historyKey);

  static Future<List<BrowserEntry>> bookmarks() => _read(_bookmarkKey);

  static Future<void> addHistory(String title, String url) async {
    if (url.trim().isEmpty) return;
    final items = await history();
    items.removeWhere((item) => item.url == url);
    items.insert(0, BrowserEntry(title: title.trim().isEmpty ? url : title.trim(), url: url, savedAt: DateTime.now().millisecondsSinceEpoch));
    await _write(_historyKey, items.take(80).toList());
  }

  static Future<void> removeHistory(String url) async {
    final items = await history();
    items.removeWhere((item) => item.url == url);
    await _write(_historyKey, items);
  }

  static Future<void> clearHistory() => _write(_historyKey, []);

  static Future<bool> isBookmarked(String url) async {
    final items = await bookmarks();
    return items.any((item) => item.url == url);
  }

  static Future<bool> toggleBookmark(String title, String url) async {
    final items = await bookmarks();
    final exists = items.any((item) => item.url == url);
    if (exists) {
      items.removeWhere((item) => item.url == url);
    } else {
      items.insert(0, BrowserEntry(title: title.trim().isEmpty ? url : title.trim(), url: url, savedAt: DateTime.now().millisecondsSinceEpoch));
    }
    await _write(_bookmarkKey, items);
    return !exists;
  }

  static Future<void> removeBookmark(String url) async {
    final items = await bookmarks();
    items.removeWhere((item) => item.url == url);
    await _write(_bookmarkKey, items);
  }

  static Future<void> clearBookmarks() => _write(_bookmarkKey, []);

  static Future<List<BrowserEntry>> _read(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    return decoded.whereType<Map>().map((item) => BrowserEntry.fromJson(Map<String, dynamic>.from(item))).where((item) => item.url.isNotEmpty).toList();
  }

  static Future<void> _write(String key, List<BrowserEntry> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(items.map((item) => item.toJson()).toList()));
  }
}

class BrowserPrefs {
  final String searchEngine;
  final String homepage;
  final bool javascript;
  final bool desktop;

  const BrowserPrefs({
    required this.searchEngine,
    required this.homepage,
    required this.javascript,
    required this.desktop,
  });

  static const fallback = BrowserPrefs(
    searchEngine: 'google',
    homepage: 'https://www.google.com',
    javascript: true,
    desktop: false,
  );

  static Future<BrowserPrefs> load() async {
    final prefs = await SharedPreferences.getInstance();
    return BrowserPrefs(
      searchEngine: prefs.getString('browser_search_engine') ?? 'google',
      homepage: prefs.getString('browser_homepage') ?? 'https://www.google.com',
      javascript: prefs.getBool('browser_javascript') ?? true,
      desktop: prefs.getBool('browser_desktop_site') ?? false,
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('browser_search_engine', searchEngine);
    await prefs.setString('browser_homepage', homepage);
    await prefs.setBool('browser_javascript', javascript);
    await prefs.setBool('browser_desktop_site', desktop);
  }

  BrowserPrefs copyWith({String? searchEngine, String? homepage, bool? javascript, bool? desktop}) {
    return BrowserPrefs(
      searchEngine: searchEngine ?? this.searchEngine,
      homepage: homepage ?? this.homepage,
      javascript: javascript ?? this.javascript,
      desktop: desktop ?? this.desktop,
    );
  }
}

const browserSearchUrls = {
  'google': 'https://www.google.com/search?q=',
  'duckduckgo': 'https://duckduckgo.com/?q=',
  'bing': 'https://www.bing.com/search?q=',
};

const browserDesktopAgent = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

String browserTarget(String raw, BrowserPrefs prefs) {
  final text = raw.trim();
  if (text.isEmpty) return prefs.homepage;
  final looksLikeUrl = text.contains('.') && !text.contains(' ');
  if (looksLikeUrl) {
    final withScheme = text.contains('://') ? text : 'https://$text';
    final uri = Uri.tryParse(withScheme);
    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) return uri.toString();
  }
  final base = browserSearchUrls[prefs.searchEngine] ?? browserSearchUrls['google']!;
  return '$base${Uri.encodeQueryComponent(text)}';
}
