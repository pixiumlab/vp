import '../utils/app_colors.dart';
import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:google_fonts/google_fonts.dart';

import '../widget/app_gradient.dart';
import 'browser_session.dart';
import 'browser_store.dart';

class BrowserTabsPage extends StatelessWidget {
  final BrowserSession session;

  const BrowserTabsPage({super.key, required this.session});

  void _requestNewTab(BuildContext context, String result) {
    if (session.tabs.length >= 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Close a tab before opening another. 10 tabs are open.'.tr)),
      );
      return;
    }
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: session,
      builder: (context, _) {
        final dark = session.tabs.isNotEmpty && session.current.incognito;
        final bg = dark ? const Color(0xFF202124) : AppColors.appBgColor;
        final card = dark ? const Color(0xFF2A2B31) : const Color(0xFF0C2C4A);
        final text = dark ? Colors.white : Colors.white;
        final page = Scaffold(
          backgroundColor: dark ? bg : Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            foregroundColor: text,
            elevation: 0,
            title: Text('@count tabs'.trParams({'count': '${session.tabs.length}'}), style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
            actions: [
              IconButton(
                tooltip: 'New tab'.tr,
                onPressed: () => _requestNewTab(context, 'new-tab'),
                icon: const Icon(Icons.add),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop('close-all'),
                child: Text('Close all'.tr),
              ),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final crossAxisCount = w >= 920 ? 4 : w >= 620 ? 3 : 2;
              return GridView.builder(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                itemCount: session.tabs.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  mainAxisExtent: 104,
                ),
                itemBuilder: (context, index) {
                  final tab = session.tabs[index];
                  final selected = index == session.index;
                  return Material(
                    color: card,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        session.select(index);
                        Navigator.of(context).pop();
                      },
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selected
                                ? (tab.incognito ? const Color(0xFFC4B5FD) : const Color(0xFF2F6B4F))
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  tab.incognito ? Icons.privacy_tip : Icons.public,
                                  size: 14,
                                  color: tab.incognito ? const Color(0xFFC4B5FD) : const Color(0xFF2F6B4F),
                                ),
                                const Spacer(),
                                InkWell(
                                  onTap: () {
                                    final kept = session.close(index);
                                    if (!kept && context.mounted) Navigator.of(context).pop('close-all');
                                  },
                                  child: Icon(Icons.close, size: 16, color: text),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              tab.title.tr,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.poppins(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: text,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              Uri.tryParse(tab.url)?.host ?? tab.url,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.poppins(
                                fontSize: 11,
                                color: text.withValues(alpha: 0.6),
                                height: 1.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _requestNewTab(context, 'new-tab'),
                      icon: const Icon(Icons.add),
                      label: Text('New tab'.tr),
                    ),
                  ),
                  const SizedBox(width: 10),
                  IconButton.filledTonal(
                    tooltip: 'New incognito tab'.tr,
                    onPressed: () => _requestNewTab(context, 'new-incognito'),
                    icon: const Icon(Icons.privacy_tip_outlined),
                  ),
                ],
              ),
            ),
          ),
        );
        if (dark) return page;
        return Stack(
          children: [
            const Positioned.fill(child: AppGradient(deep: true)),
            page,
          ],
        );
      },
    );
  }
}

class BrowserListPage extends StatefulWidget {
  final BrowserSession session;
  final bool bookmarks;

  const BrowserListPage({super.key, required this.session, required this.bookmarks});

  @override
  State<BrowserListPage> createState() => _BrowserListPageState();
}

class _BrowserListPageState extends State<BrowserListPage> {
  List<BrowserEntry> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = widget.bookmarks ? await BrowserStore.bookmarks() : await BrowserStore.history();
    if (mounted) setState(() => _items = items);
  }

  Future<void> _clear() async {
    if (widget.bookmarks) {
      await BrowserStore.clearBookmarks();
    } else {
      await BrowserStore.clearHistory();
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.bookmarks ? 'Bookmarks' : 'History';
    return GradientScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(title.tr, style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
        actions: [
          if (_items.isNotEmpty) TextButton(onPressed: _clear, child: Text('Clear'.tr)),
        ],
      ),
      body: _items.isEmpty
          ? Center(child: Text('Nothing here yet.'.tr, style: GoogleFonts.poppins(color: const Color(0xFFD6E7F5))))
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final item = _items[index];
                return Material(
                  color: const Color(0xFF0C2C4A),
                  borderRadius: BorderRadius.circular(16),
                  child: ListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    leading: CircleAvatar(
                      backgroundColor: const Color(0xFF0C2C4A),
                      child: Icon(widget.bookmarks ? Icons.star : Icons.history, color: AppColors.appPrimaryColor),
                    ),
                    title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
                    subtitle: Text(item.url, maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () async {
                        if (widget.bookmarks) {
                          await BrowserStore.removeBookmark(item.url);
                        } else {
                          await BrowserStore.removeHistory(item.url);
                        }
                        await _load();
                      },
                    ),
                    onTap: () {
                      widget.session.open(item.url, incognito: false);
                      Navigator.of(context).pop();
                    },
                  ),
                );
              },
            ),
    );
  }
}

class BrowserSettingsPage extends StatefulWidget {
  final BrowserPrefs current;

  const BrowserSettingsPage({super.key, required this.current});

  @override
  State<BrowserSettingsPage> createState() => _BrowserSettingsPageState();
}

class _BrowserSettingsPageState extends State<BrowserSettingsPage> {
  late BrowserPrefs _prefs;
  late final TextEditingController _home;

  @override
  void initState() {
    super.initState();
    _prefs = widget.current;
    _home = TextEditingController(text: widget.current.homepage);
  }

  @override
  void dispose() {
    _home.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final next = _prefs.copyWith(homepage: browserTarget(_home.text, _prefs));
    await next.save();
    if (mounted) Navigator.of(context).pop(next);
  }

  Future<void> _clearCookies() async {
    await CookieManager.instance().deleteAllCookies();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Cookies cleared'.tr)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return GradientScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text('Browser settings'.tr, style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
        actions: [TextButton(onPressed: _save, child: Text('Save'.tr))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _card(child: Column(
            children: [
              ListTile(
                title: Text('Search engine'.tr, style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
                trailing: DropdownButton<String>(
                  value: _prefs.searchEngine,
                  items: [
                    DropdownMenuItem(value: 'google', child: Text('Google'.tr)),
                    DropdownMenuItem(value: 'duckduckgo', child: Text('DuckDuckGo'.tr)),
                    DropdownMenuItem(value: 'bing', child: Text('Bing'.tr)),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() => _prefs = _prefs.copyWith(searchEngine: value));
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: TextField(
                  controller: _home,
                  decoration: InputDecoration(labelText: 'Homepage'.tr, border: const OutlineInputBorder()),
                ),
              ),
              SwitchListTile(
                title: Text('JavaScript'.tr, style: GoogleFonts.poppins()),
                value: _prefs.javascript,
                onChanged: (value) => setState(() => _prefs = _prefs.copyWith(javascript: value)),
              ),
              SwitchListTile(
                title: Text('Desktop mode'.tr, style: GoogleFonts.poppins()),
                subtitle: Text('Open sites with a desktop layout'.tr),
                value: _prefs.desktop,
                onChanged: (value) => setState(() => _prefs = _prefs.copyWith(desktop: value)),
              ),
            ],
          )),
          const SizedBox(height: 16),
          _card(child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: Text('Clear history'.tr, style: GoogleFonts.poppins()),
                onTap: () async {
                  await BrowserStore.clearHistory();
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('History cleared'.tr)));
                },
              ),
              ListTile(
                leading: const Icon(Icons.star_outline),
                title: Text('Clear bookmarks'.tr, style: GoogleFonts.poppins()),
                onTap: () async {
                  await BrowserStore.clearBookmarks();
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Bookmarks cleared'.tr)));
                },
              ),
              ListTile(
                leading: const Icon(Icons.cookie_outlined),
                title: Text('Clear cookies'.tr, style: GoogleFonts.poppins()),
                onTap: _clearCookies,
              ),
            ],
          )),
        ],
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      decoration: BoxDecoration(color: const Color(0xCC0A2744), borderRadius: BorderRadius.circular(20)),
      child: child,
    );
  }
}
