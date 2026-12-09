import '../utils/app_colors.dart';
import 'package:get/get.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;

import '../utils/app_strings.dart';
import '../widget/app_gradient.dart';
import '../widget/vpn_ip_banner.dart';
import 'browser_screen.dart';
import 'browser_session.dart';
import 'browser_store.dart';

class BrowserHomeScreen extends StatefulWidget {
  final BrowserSession? session;
  final bool incognito;
  final bool embedded;

  const BrowserHomeScreen({
    super.key,
    this.session,
    this.incognito = false,
    this.embedded = false,
  });

  @override
  State<BrowserHomeScreen> createState() => _BrowserHomeScreenState();
}

class _BrowserHomeScreenState extends State<BrowserHomeScreen> {
  final _search = TextEditingController();
  List<Map<String, String>> _shortcuts = [];
  bool _incognito = false;
  BrowserPrefs _prefs = BrowserPrefs.fallback;

  bool get _dark => _incognito;

  @override
  void initState() {
    super.initState();
    _incognito = widget.incognito;
    _load();
  }

  Future<void> _load() async {
    final prefs = await BrowserPrefs.load();
    if (mounted) setState(() => _prefs = prefs);
    try {
      final response = await http
          .get(Uri.parse('${AppStrings.baseUrl}${AppStrings.browserShortcutsUrl}'))
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return;
      final decoded = jsonDecode(response.body);
      if (decoded is! List || !mounted) return;
      final items = <Map<String, String>>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final title = (item['title'] ?? '').toString().trim();
        final url = (item['url'] ?? '').toString().trim();
        if (title.isEmpty || url.isEmpty) continue;
        items.add({'title': title, 'url': url});
      }
      setState(() => _shortcuts = items);
    } catch (_) {}
  }

  Future<void> _open(String raw) async {
    final url = browserTarget(raw, _prefs);
    final session = widget.session;
    if (session != null) {
      session.open(url, incognito: _incognito);
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final created = BrowserSession(prefs: _prefs);
    created.open(url, incognito: _incognito);
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => BrowserScreen(session: created)));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Colors.white;
    final muted = _dark ? const Color(0xFFE4E4EE) : const Color(0xFFE7F2FA);
    final card = _dark ? const Color(0xFF2A2B31) : const Color(0xCC0A2744);
    final accent = _dark ? const Color(0xFFC4B5FD) : AppColors.appPrimaryColor;

    final content = ListView(
        padding: EdgeInsets.fromLTRB(20, widget.embedded ? 16 : 8, 20, 28),
        children: [
          if (widget.embedded) const VpnIpBanner(),
          if (widget.embedded)
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                tooltip: 'Incognito'.tr,
                onPressed: () => setState(() => _incognito = !_incognito),
                icon: Icon(Icons.privacy_tip_outlined, color: _incognito ? accent : text),
              ),
            ),
          Text(
            _dark ? 'Private search'.tr : 'Search the web'.tr,
            style: GoogleFonts.poppins(fontSize: 28, fontWeight: FontWeight.w700, color: text, height: 1.15),
          ),
          const SizedBox(height: 8),
          Text(
            'Pages opened from here are not saved to history'.tr,
            style: GoogleFonts.poppins(fontSize: 13, color: muted),
          ),
          const SizedBox(height: 22),
          Container(
            decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(28),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: _dark ? 0.2 : 0.05), blurRadius: 18, offset: const Offset(0, 8))],
            ),
            child: TextField(
              controller: _search,
              style: GoogleFonts.poppins(color: text),
              textInputAction: TextInputAction.search,
              onSubmitted: _open,
              decoration: InputDecoration(
                hintText: 'Search or type an address'.tr,
                hintStyle: GoogleFonts.poppins(color: muted, fontSize: 14),
                prefixIcon: Icon(Icons.search, color: accent),
                suffixIcon: IconButton(
                  onPressed: () => _open(_search.text),
                  icon: Icon(Icons.arrow_forward_rounded, color: accent),
                ),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 18),
              ),
            ),
          ),
          const SizedBox(height: 28),
          Text('Shortcuts'.tr, style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700, color: text)),
          const SizedBox(height: 14),
          if (_shortcuts.isEmpty)
            Text('No shortcuts yet!'.tr, style: GoogleFonts.poppins(color: muted))
          else
            LayoutBuilder(
              builder: (context, constraints) {
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _shortcuts.length,
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 96,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    mainAxisExtent: 92,
                  ),
                  itemBuilder: (context, index) {
                    final item = _shortcuts[index];
                    final color = _palette[index % _palette.length];
                    return Material(
                      color: card,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _open(item['url']!),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              CircleAvatar(
                                radius: 16,
                                backgroundColor: color,
                                child: Text(
                                  item['title']!.substring(0, 1).toUpperCase(),
                                  style: GoogleFonts.poppins(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                item['title']!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: GoogleFonts.poppins(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: text,
                                  height: 1.15,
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
        ],
      );

    if (widget.embedded) {
      return AppGradient(deep: true, child: content);
    }

    final page = Scaffold(
      backgroundColor: _dark ? const Color(0xFF202124) : Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: text,
        elevation: 0,
        title: Text(_dark ? 'Incognito'.tr : 'Browser'.tr, style: GoogleFonts.poppins(fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: 'Incognito'.tr,
            onPressed: () => setState(() => _incognito = !_incognito),
            icon: Icon(Icons.privacy_tip_outlined, color: _incognito ? accent : text),
          ),
        ],
      ),
      body: content,
    );
    if (_dark) return page;
    return Stack(
      children: [
        const Positioned.fill(child: AppGradient(deep: true)),
        page,
      ],
    );
  }
}

const _palette = [
  Color(0xFF1877F2),
  Color(0xFFE11D48),
  Color(0xFF111827),
  Color(0xFF0F766E),
  Color(0xFF7C3AED),
  Color(0xFFD97706),
];
