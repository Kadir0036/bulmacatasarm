import 'dart:ui';
import 'puzzle_engine.dart';

/// Gerçek jigsaw geometrisi: komşu parçaların kenarları birbirini tamamlar.
/// Parça yerel koordinatta [0,c]x[0,c] hücresine çizilir; çıkıntılar dışarı taşar.
class PieceGeometry {
  static Path build(PuzzlePiece p, double c) {
    final path = Path()..moveTo(0, 0);
    _side(path, 0, 0, 1, 0, 0, -1, c, p.top);
    _side(path, c, 0, 0, 1, 1, 0, c, p.right);
    _side(path, c, c, -1, 0, 0, 1, c, p.bottom);
    _side(path, 0, c, 0, -1, -1, 0, c, p.left);
    path.close();
    return path;
  }

  static void _side(Path path, double ax, double ay, double dx, double dy,
      double nx, double ny, double c, int s) {
    Offset pt(double u, double v) =>
        Offset(ax + dx * u * c + nx * v * c * s, ay + dy * u * c + ny * v * c * s);
    void line(double u, double v) {
      final o = pt(u, v);
      path.lineTo(o.dx, o.dy);
    }

    void cubic(double u1, double v1, double u2, double v2, double u3, double v3) {
      final a = pt(u1, v1), b = pt(u2, v2), e = pt(u3, v3);
      path.cubicTo(a.dx, a.dy, b.dx, b.dy, e.dx, e.dy);
    }

    if (s == 0) {
      line(1, 0);
      return;
    }
    line(0.42, 0);
    cubic(0.425, 0.03, 0.435, 0.055, 0.44, 0.07);
    cubic(0.20, 0.26, 0.80, 0.26, 0.56, 0.07);
    cubic(0.565, 0.055, 0.575, 0.03, 0.58, 0);
    line(1, 0);
  }
}
