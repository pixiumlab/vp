import 'package:flutter/material.dart';

class AppGradient extends StatelessWidget {
  const AppGradient({super.key, this.child, this.deep = false});

  final Widget? child;
  final bool deep;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: deep
              ? const [
                  Color(0xFF020C18),
                  Color(0xFF03182C),
                  Color(0xFF010A14),
                  Color(0xFF01060C),
                ]
              : const [
                  Color(0xFF04182E),
                  Color(0xFF06345C),
                  Color(0xFF021428),
                  Color(0xFF010A16),
                ],
          stops: const [0, 0.38, 0.72, 1],
        ),
      ),
      child: CustomPaint(
        painter: _AppGlowPainter(deep: deep),
        child: child ?? const SizedBox.expand(),
      ),
    );
  }
}

class GradientScaffold extends StatelessWidget {
  const GradientScaffold({
    super.key,
    this.appBar,
    required this.body,
    this.bottomNavigationBar,
  });

  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? bottomNavigationBar;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned.fill(child: AppGradient(deep: true)),
        Scaffold(
          backgroundColor: Colors.transparent,
          appBar: appBar,
          body: body,
          bottomNavigationBar: bottomNavigationBar,
        ),
      ],
    );
  }
}

class _AppGlowPainter extends CustomPainter {
  const _AppGlowPainter({required this.deep});

  final bool deep;

  @override
  void paint(Canvas canvas, Size size) {
    void glow(Offset center, double radius, List<Color> colors) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(colors: colors).createShader(
            Rect.fromCircle(center: center, radius: radius),
          ),
      );
    }

    if (deep) {
      glow(Offset(size.width * 0.82, size.height * 0.08), size.width * 0.42, const [Color(0x1838CFFF), Color(0x0038CFFF)]);
      glow(Offset(size.width * 0.5, size.height * 0.28), size.width * 0.5, const [Color(0x141AD8FF), Color(0x0014B4FF)]);
      return;
    }

    glow(Offset(size.width * 0.82, size.height * 0.08), size.width * 0.55, const [Color(0x5538CFFF), Color(0x0038CFFF)]);
    glow(Offset(size.width * 0.5, size.height * 0.34), size.width * 0.72, const [Color(0x441AD8FF), Color(0x0014B4FF)]);
    glow(Offset(size.width * 0.12, size.height * 0.72), size.width * 0.42, const [Color(0x3328E0C8), Color(0x0028E0C8)]);
  }

  @override
  bool shouldRepaint(covariant _AppGlowPainter oldDelegate) => oldDelegate.deep != deep;
}
