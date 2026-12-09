import 'dart:convert';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzle_dunyasi/engine/puzzle_engine.dart';

PuzzleEngine make({int cols = 6, int rows = 4, int seed = 3, double cell = 50}) =>
    PuzzleEngine.create(cols: cols, rows: rows, cell: cell, boardX: 100,
        boardY: 100, tableW: 100 + cols * cell + 100,
        tableH: 100 + rows * cell + 100, seed: seed, scatter: false);

List<double> positions(PuzzleEngine e) => [for (final p in e.pieces) ...[p.x, p.y]];

void main() {
  test('bütün puzzle parçaları benzersizdir ve kenarlar tamamlayıcıdır', () {
    final e = make();
    expect(e.pieces.length, 24);
    expect(e.order.toSet().length, 24);
    for (final p in e.pieces) {
      if (p.col < e.cols - 1) expect(p.right, -e.pieces[p.id + 1].left);
      if (p.row < e.rows - 1) expect(p.bottom, -e.pieces[p.id + e.cols].top);
      if (p.row == 0) expect(p.top, 0);
      if (p.col == 0) expect(p.left, 0);
      if (p.row == e.rows - 1) expect(p.bottom, 0);
      if (p.col == e.cols - 1) expect(p.right, 0);
    }
  });

  test('hedefe yaklaşan parça tam hedef koordinatına mıknatıs gibi oturur', () {
    final e = make();
    final p = e.pieces[7];
    e.setPosition(7, p.tx + 8, p.ty - 6);
    final r = e.drop(7, snap: 20);
    expect(r.snapped, true);
    expect(p.x, p.tx);
    expect(p.y, p.ty);
    expect(e.isPlaced(7), true);
  });

  test('hedefin uzağındaki yanlış parça bırakıldığı yerde kalır', () {
    final e = make();
    e.setPosition(5, 18, 24);
    final r = e.drop(5, snap: 10);
    expect(r.snapped, false);
    expect(e.pieces[5].x, 18);
    expect(e.pieces[5].y, 24);
    expect(e.isPlaced(5), false);
  });

  test('doğru yerleşen parça yeniden hareket ettirilebilir ve tekrar oturabilir', () {
    final e = make();
    final p = e.pieces[2];
    e.setPosition(2, p.tx, p.ty);
    expect(e.isPlaced(2), true);
    e.moveGroup(2, 35, 20);
    expect(e.isPlaced(2), false);
    expect(e.pieces[2].x, p.tx + 35);
    e.drop(2, snap: 50);
    expect(e.isPlaced(2), true);
  });

  test('hiçbir parça otomatik grup oluşturmaz; hareket bağımsızdır', () {
    final e = make();
    e.setPosition(0, e.pieces[0].tx, e.pieces[0].ty);
    e.setPosition(1, e.pieces[1].tx, e.pieces[1].ty);
    e.drop(0, snap: 5);
    e.drop(1, snap: 5);
    expect(e.members(0), [0]);
    expect(e.members(1), [1]);
    expect(e.areLinked(0, 1), false);
    final x = e.pieces[1].x;
    e.moveGroup(0, 30, 0);
    expect(e.pieces[1].x, x);
  });

  test('geri al konumları geri yükler', () {
    final e = make();
    final before = positions(e);
    e.checkpoint();
    e.moveGroup(3, 45, 27);
    expect(e.undo(), true);
    expect(positions(e), before);
  });

  test('kayıt gidiş-dönüş parça konumlarını ve süreyi korur', () {
    final e = make();
    e.moveGroup(4, 20, 30);
    e.elapsedSeconds = 77;
    final copy = PuzzleEngine.fromJson(jsonDecode(jsonEncode(e.toJson())) as Map<String, dynamic>);
    expect(positions(copy), positions(e));
    expect(copy.elapsedSeconds, 77);
    expect(copy.members(4), [4]);
  });

  test('ipucu bir parçayı hedefe yerleştirir ve sayacı artırır', () {
    final e = make();
    final h = e.hint(Random(4));
    expect(h, isNotNull);
    expect(e.isPlaced(h!.pieceId), true);
    expect(e.hintsUsed, 1);
  });
}
