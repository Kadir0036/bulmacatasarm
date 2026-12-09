import 'dart:math';
import 'dart:ui' as ui;
import 'dart:ui';

/// Özgün, lisans sorunu olmayan, kodla çizilen alacakaranlık manzarası.
Future<ui.Image> generateLandscape(int w, int h) async {
  final rec = ui.PictureRecorder();
  final W = w.toDouble(), H = h.toDouble();
  final c = Canvas(rec, Rect.fromLTWH(0, 0, W, H));
  final rnd = Random(42);
  final horizon = H * 0.62;

  c.drawRect(
    Rect.fromLTWH(0, 0, W, horizon),
    Paint()
      ..shader = ui.Gradient.linear(Offset.zero, Offset(0, horizon), const [
        Color(0xFF16224F),
        Color(0xFF5B4E94),
        Color(0xFFE9895A),
        Color(0xFFFFD39A),
      ], const [0, 0.45, 0.82, 1]),
  );
  for (var i = 0; i < 160; i++) {
    c.drawCircle(Offset(rnd.nextDouble() * W, rnd.nextDouble() * horizon * 0.5),
        0.6 + rnd.nextDouble() * 1.6,
        Paint()..color = Color.fromRGBO(255, 255, 255, 0.3 + rnd.nextDouble() * 0.6));
  }
  final sun = Offset(W * 0.66, horizon * 0.86);
  c.drawCircle(
      sun,
      W * 0.35,
      Paint()
        ..shader = ui.Gradient.radial(sun, W * 0.35, const [
          Color(0xCCFFE2A8),
          Color(0x00FFB060),
        ]));
  c.drawCircle(sun, W * 0.05, Paint()..color = const Color(0xFFFFF0CC));
  for (var i = 0; i < 7; i++) {
    final cx = rnd.nextDouble() * W, cy = H * (0.1 + rnd.nextDouble() * 0.35);
    c.drawOval(Rect.fromCenter(center: Offset(cx, cy), width: W * 0.35, height: H * 0.025),
        Paint()
          ..color = Color.fromRGBO(255, 190, 150, 0.35)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, H * 0.012));
  }

  void ridge(double base, double amp, Color col, double ph) {
    final p = Path()..moveTo(0, horizon + 2);
    for (var x = 0.0; x <= W; x += W / 60) {
      final y = base -
          amp * (0.5 * sin(x / W * 5 + ph) + 0.3 * sin(x / W * 13 + ph * 2) +
              0.2 * sin(x / W * 29 + ph * 3));
      p.lineTo(x, y);
    }
    p.lineTo(W, horizon + 2);
    p.close();
    c.drawPath(p, Paint()..color = col);
  }

  ridge(horizon - H * 0.10, H * 0.08, const Color(0xFF4A4378), 1);
  ridge(horizon - H * 0.05, H * 0.07, const Color(0xFF2F3563), 2.5);
  ridge(horizon - H * 0.01, H * 0.05, const Color(0xFF1B2646), 4);

  c.drawRect(
    Rect.fromLTWH(0, horizon, W, H - horizon),
    Paint()
      ..shader = ui.Gradient.linear(Offset(0, horizon), Offset(0, H), const [
        Color(0xFF8B5E6B),
        Color(0xFF2B3F6E),
        Color(0xFF0B1430),
      ], const [0, 0.35, 1]),
  );
  for (var i = 0; i < 260; i++) {
    final y = horizon + 4 + rnd.nextDouble() * (H - horizon) * 0.8;
    final near = (1 - (sun.dx - rnd.nextDouble() * W).abs() / W).clamp(0.0, 1.0);
    final x = sun.dx + (rnd.nextDouble() - 0.5) * W * (0.2 + (y - horizon) / H);
    c.drawLine(Offset(x, y), Offset(x + 10 + rnd.nextDouble() * 40, y),
        Paint()
          ..strokeWidth = 1.2
          ..color = Color.fromRGBO(255, 214, 150, 0.15 + 0.5 * near));
  }

  final hill = Path()..moveTo(0, H);
  for (var x = 0.0; x <= W; x += W / 40) {
    hill.lineTo(x, H * 0.93 - H * 0.03 * sin(x / W * 6) - H * 0.02 * sin(x / W * 17));
  }
  hill.lineTo(W, H);
  hill.close();
  c.drawPath(hill, Paint()..color = const Color(0xFF0E1C1A));
  for (var i = 0; i < 26; i++) {
    final tx = (i < 13 ? rnd.nextDouble() * 0.38 : 0.62 + rnd.nextDouble() * 0.38) * W;
    final base = H * (0.92 + rnd.nextDouble() * 0.06);
    final th = H * (0.06 + rnd.nextDouble() * 0.09);
    for (var k = 0; k < 3; k++) {
      final w2 = th * (0.34 - k * 0.07);
      final y0 = base - th * (0.25 * k);
      c.drawPath(
          Path()
            ..moveTo(tx - w2, y0)
            ..lineTo(tx, y0 - th * 0.5)
            ..lineTo(tx + w2, y0)
            ..close(),
          Paint()..color = const Color(0xFF0A1514));
    }
  }
  return rec.endRecording().toImage(w, h);
}
