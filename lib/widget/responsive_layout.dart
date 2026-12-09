import 'package:flutter/material.dart';

import '../utils/app_platform.dart';

/// Centers content with a max width on desktop/wide windows.
class ResponsiveBody extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry padding;

  /// When true, centers [child] vertically when the viewport is taller than content.
  final bool centerInViewport;

  const ResponsiveBody({
    super.key,
    required this.child,
    this.maxWidth = 520,
    this.padding = const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
    this.centerInViewport = false,
  });

  @override
  Widget build(BuildContext context) {
    final wide = AppPlatform.isDesktop;
    final horizontal = wide ? 40.0 : 24.0;
    final vertical = wide ? 28.0 : 16.0;

    final content = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: wide ? maxWidth : double.infinity),
      child: child,
    );

    if (!centerInViewport) {
      return Align(
        alignment: Alignment.topCenter,
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: vertical),
          child: content,
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final minHeight = constraints.maxHeight - vertical * 2;
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: vertical),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight < 0 ? 0 : minHeight),
            child: Center(child: content),
          ),
        );
      },
    );
  }
}

/// Home VPN layout: single column on narrow desktop, side-by-side on very wide.
class ResponsiveVpnHomeBody extends StatelessWidget {
  final Widget topSection;
  final List<Widget> cards;

  static const double _cardGap = 16;

  const ResponsiveVpnHomeBody({
    super.key,
    required this.topSection,
    required this.cards,
  });

  List<Widget> _spacedCards() {
    if (cards.isEmpty) return const [];
    final out = <Widget>[cards.first];
    for (var i = 1; i < cards.length; i++) {
      out.add(const SizedBox(height: _cardGap));
      out.add(cards[i]);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = useDesktopLayout(width);

    if (!wide) {
      return SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          children: [
            topSection,
            const SizedBox(height: 20),
            ..._spacedCards(),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(32, 8, 32, 32),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 5,
                child: Column(
                  children: [topSection, const SizedBox(height: 24)],
                ),
              ),
              const SizedBox(width: 28),
              Expanded(
                flex: 4,
                child: Column(
                  children: _spacedCards(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}