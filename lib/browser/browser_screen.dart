import '../utils/app_colors.dart';
import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:google_fonts/google_fonts.dart';

import '../controller/vpn_link_controller.dart';
import '../widget/app_gradient.dart';
import '../widget/vpn_ip_banner.dart';
import 'browser_home_screen.dart';
import 'browser_library.dart';
import 'browser_session.dart';
import 'browser_store.dart';

class BrowserScreen extends StatefulWidget {
  final BrowserSession session;

  const BrowserScreen({super.key, required this.session});

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> {
  final _address = TextEditingController();
  bool _editing = false;

  BrowserSession get session => widget.session;
  BrowserTab get tab => session.current;
  bool get _dark => tab.incognito;

  @override
  void initState() {
    super.initState();
    session.addListener(_onSession);
    _address.text = tab.url;
    VpnLinkController.ensure.refreshIp();
  }

  void _onSession() {
    if (!mounted) return;
    if (session.tabs.isEmpty) {
      return;
    }
    setState(() {
      if (!_editing) _address.text = tab.url;
    });
    _refreshBookmark();
  }

  Future<void> _refreshBookmark() async {
    final marked = await BrowserStore.isBookmarked(tab.url);
    if (mounted && tab.bookmarked != marked) setState(() => tab.bookmarked = marked);
  }

  Future<void> _go(String raw) async {
    final url = browserTarget(raw, session.prefs);
    _editing = false;
    FocusScope.of(context).unfocus();
    tab.url = url;
    await tab.controller?.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
    setState(() => _address.text = url);
  }

  Future<void> _toggleBookmark() async {
    final added = await BrowserStore.toggleBookmark(tab.title, tab.url);
    if (mounted) {
      setState(() => tab.bookmarked = added);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(added ? 'Saved to bookmarks'.tr : 'Bookmark removed'.tr)));
    }
  }

  Future<void> _openTabs() async {
    final result = await Navigator.of(context).push(MaterialPageRoute(builder: (_) => BrowserTabsPage(session: session)));
    if (!mounted) return;
    if (result == 'close-all') {
      Navigator.of(context).pop();
      return;
    }
    if (result == 'new-tab' || result == 'new-incognito') {
      await _newTab(incognito: result == 'new-incognito');
      return;
    }
    if (session.tabs.isEmpty) return;
    setState(() => _address.text = tab.url);
  }

  Future<void> _newTab({required bool incognito}) async {
    if (session.tabs.length >= 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Close a tab before opening another. 10 tabs are open.'.tr)),
      );
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => BrowserHomeScreen(session: session, incognito: incognito),
    ));
    if (!mounted || session.tabs.isEmpty) return;
    setState(() {
      _editing = false;
      _address.text = tab.url;
    });
  }

  @override
  void dispose() {
    session.removeListener(_onSession);
    session.release();
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (session.tabs.isEmpty) return const Scaffold(body: SizedBox.shrink());
    final bg = _dark ? const Color(0xFF202124) : AppColors.appBgColor;
    final card = _dark ? const Color(0xFF2A2B31) : const Color(0xFF0C2C4A);
    final text = _dark ? Colors.white : Colors.white;
    final accent = _dark ? const Color(0xFFC4B5FD) : const Color(0xFF2F6B4F);

    final page = Scaffold(
      backgroundColor: _dark ? bg : Colors.transparent,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
              child: Row(
                children: [
                  IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.arrow_back, color: text)),
                  Expanded(
                    child: Container(
                      height: 46,
                      decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(24)),
                      child: TextField(
                        controller: _address,
                        style: GoogleFonts.poppins(fontSize: 13, color: text),
                        onTap: () => _editing = true,
                        onSubmitted: _go,
                        decoration: InputDecoration(
                          hintText: 'Search or address'.tr,
                          prefixIcon: Icon(tab.url.startsWith('https') ? Icons.lock_outline : Icons.public, size: 18, color: accent),
                          suffixIcon: tab.loading
                              ? IconButton(onPressed: () => tab.controller?.stopLoading(), icon: Icon(Icons.close, color: text))
                              : IconButton(onPressed: () => tab.controller?.reload(), icon: Icon(Icons.refresh, color: text)),
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                  ),
                  if (_dark)
                    const Padding(
                      padding: EdgeInsets.only(left: 6),
                      child: Icon(Icons.privacy_tip, color: Color(0xFFC4B5FD), size: 20),
                    ),
                ],
              ),
            ),
            const VpnIpBanner(),
            if (tab.loading) LinearProgressIndicator(value: tab.progress == 0 ? null : tab.progress / 100, minHeight: 2, color: accent),
            if (tab.finding)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  controller: tab.findController,
                  autofocus: true,
                  style: GoogleFonts.poppins(color: text),
                  decoration: InputDecoration(
                    hintText: 'Find on page'.tr,
                    filled: true,
                    fillColor: card,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                    suffixIcon: IconButton(onPressed: () => setState(() => tab.finding = false), icon: const Icon(Icons.close)),
                  ),
                  onChanged: (value) => tab.finder.findAll(find: value),
                ),
              ),
            Expanded(
              child: IndexedStack(
                index: session.index,
                children: [
                  for (final item in session.tabs)
                    InAppWebView(
                      key: ObjectKey(item),
                      initialUrlRequest: URLRequest(url: WebUri(item.url)),
                      findInteractionController: item.finder,
                      initialSettings: InAppWebViewSettings(
                        javaScriptEnabled: session.prefs.javascript,
                        incognito: item.incognito,
                        userAgent: session.prefs.desktop ? browserDesktopAgent : '',
                        mediaPlaybackRequiresUserGesture: true,
                        allowsInlineMediaPlayback: true,
                        useHybridComposition: true,
                      ),
                      onWebViewCreated: (controller) => item.controller = controller,
                      onLoadStart: (controller, url) {
                        item.loading = true;
                        item.url = url?.toString() ?? item.url;
                        session.changed();
                      },
                      onProgressChanged: (controller, progress) {
                        item.progress = progress;
                        session.changed();
                      },
                      onLoadStop: (controller, url) async {
                        item.loading = false;
                        item.progress = 100;
                        item.url = url?.toString() ?? item.url;
                        item.title = (await controller.getTitle())?.trim() ?? '';
                        if (item.title.isEmpty) item.title = Uri.tryParse(item.url)?.host ?? 'New tab';
                        if (!item.incognito) await BrowserStore.addHistory(item.title, item.url);
                        item.bookmarked = await BrowserStore.isBookmarked(item.url);
                        session.changed();
                      },
                    ),
                ],
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: card,
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 12, offset: const Offset(0, -2))],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  IconButton(onPressed: () => tab.controller?.goBack(), icon: Icon(Icons.arrow_back_ios_new, color: text, size: 20)),
                  IconButton(onPressed: () => tab.controller?.goForward(), icon: Icon(Icons.arrow_forward_ios, color: text, size: 20)),
                  IconButton(
                    onPressed: _toggleBookmark,
                    icon: Icon(tab.bookmarked ? Icons.star : Icons.star_border, color: tab.bookmarked ? const Color(0xFFF5B942) : text),
                  ),
                  IconButton(onPressed: _openTabs, icon: _TabCount(count: session.tabs.length, color: text)),
                  IconButton(onPressed: () => _menu(context, text), icon: Icon(Icons.more_vert, color: text)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (_dark) return page;
    return Stack(
      children: [
        const Positioned.fill(child: AppGradient(deep: true)),
        page,
      ],
    );
  }

  Future<void> _menu(BuildContext context, Color text) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.appBgColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(width: 42, height: 4, decoration: BoxDecoration(color: Colors.grey.shade400, borderRadius: BorderRadius.circular(4))),
              _sheetTile(Icons.add, 'New tab'.tr, text, () {
                Navigator.pop(sheetContext);
                _newTab(incognito: false);
              }),
              _sheetTile(Icons.privacy_tip_outlined, 'New incognito tab'.tr, text, () {
                Navigator.pop(sheetContext);
                _newTab(incognito: true);
              }),
              _sheetTile(Icons.star_outline, 'Bookmarks'.tr, text, () {
                Navigator.pop(sheetContext);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => BrowserListPage(session: session, bookmarks: true)));
              }),
              _sheetTile(Icons.history, 'History'.tr, text, () {
                Navigator.pop(sheetContext);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => BrowserListPage(session: session, bookmarks: false)));
              }),
              SwitchListTile(
                title: Text('Desktop site'.tr, style: GoogleFonts.poppins(color: text)),
                value: session.prefs.desktop,
                onChanged: (value) async {
                  await session.applyPrefs(session.prefs.copyWith(desktop: value));
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                  await tab.controller?.reload();
                },
              ),
              _sheetTile(Icons.search, 'Find on page'.tr, text, () {
                Navigator.pop(sheetContext);
                setState(() => tab.finding = true);
              }),
              _sheetTile(Icons.tune, 'Settings'.tr, text, () async {
                Navigator.pop(sheetContext);
                final next = await Navigator.of(context).push<BrowserPrefs>(MaterialPageRoute(builder: (_) => BrowserSettingsPage(current: session.prefs)));
                if (next != null) await session.applyPrefs(next);
              }),
            ],
          ),
        );
      },
    );
  }

  Widget _sheetTile(IconData icon, String label, Color text, VoidCallback onTap) {
    return ListTile(
      leading: Icon(icon, color: text),
      title: Text(label, style: GoogleFonts.poppins(color: text, fontWeight: FontWeight.w500)),
      onTap: onTap,
    );
  }
}

class _TabCount extends StatelessWidget {
  final int count;
  final Color color;

  const _TabCount({required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: BoxDecoration(border: Border.all(color: color, width: 1.6), borderRadius: BorderRadius.circular(6)),
      child: Text('$count', style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
    );
  }
}
