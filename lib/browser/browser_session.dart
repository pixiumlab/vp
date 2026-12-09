import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'browser_store.dart';

class BrowserTab {
  BrowserTab({required this.url, required this.incognito});

  final bool incognito;
  String url;
  String title = 'New tab';
  bool loading = true;
  int progress = 0;
  bool bookmarked = false;
  InAppWebViewController? controller;
  final finder = FindInteractionController();
  final findController = TextEditingController();
  bool finding = false;
}

class BrowserSession extends ChangeNotifier {
  BrowserSession({required this.prefs});

  BrowserPrefs prefs;
  final List<BrowserTab> tabs = [];
  int index = 0;

  BrowserTab get current => tabs[index];

  void open(String url, {required bool incognito}) {
    tabs.add(BrowserTab(url: url, incognito: incognito));
    index = tabs.length - 1;
    changed();
  }

  void select(int next) {
    index = next;
    changed();
  }

  bool close(int target) {
    if (tabs.length == 1) return false;
    tabs[target].findController.dispose();
    tabs.removeAt(target);
    if (index >= tabs.length) index = tabs.length - 1;
    changed();
    return true;
  }

  void release() {
    for (final tab in tabs) {
      tab.findController.dispose();
    }
    tabs.clear();
  }

  void changed() => notifyListeners();

  Future<void> applyPrefs(BrowserPrefs next) async {
    prefs = next;
    await next.save();
    for (final tab in tabs) {
      await tab.controller?.setSettings(settings: InAppWebViewSettings(
        javaScriptEnabled: next.javascript,
        userAgent: next.desktop ? browserDesktopAgent : '',
        incognito: tab.incognito,
      ));
    }
    changed();
  }
}
