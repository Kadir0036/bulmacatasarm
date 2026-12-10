import 'dart:math';

/// Tek bir yapboz parçası. Tablo (masa) koordinatlarında çalışır.
class PuzzlePiece {
  PuzzlePiece({
    required this.id,
    required this.row,
    required this.col,
    required this.tx,
    required this.ty,
    required this.top,
    required this.right,
    required this.bottom,
    required this.left,
    required this.neighbors,
  })  : x = tx,
        y = ty;

  final int id, row, col;
  final double tx, ty; // hedef koordinat (sol-üst)
  final int top, right, bottom, left; // 1 = çıkıntı, -1 = girinti, 0 = düz
  final List<int> neighbors; // doğru komşu ID'leri
  double x, y; // mevcut konum
  double rotation = 0;
}

class DropResult {
  const DropResult(this.snapped, this.newLinks);
  final bool snapped;
  final int newLinks;
}

class HintResult {
  const HintResult(this.pieceId, this.fromX, this.fromY);
  final int pieceId;
  final double fromX, fromY;
}

/// UI'dan bağımsız puzzle motoru: geometri verisi, grup grafiği, snap,
/// karıştırma, ipucu, geri alma ve kayıt (JSON).
class PuzzleEngine {
  PuzzleEngine._({
    required this.cols,
    required this.rows,
    required this.cell,
    required this.boardX,
    required this.boardY,
    required this.tableW,
    required this.tableH,
    required this.seed,
    required this.pieces,
  }) : order = List<int>.generate(pieces.length, (i) => i);

  final int cols, rows, seed;
  final double cell, boardX, boardY, tableW, tableH;
  final List<PuzzlePiece> pieces;
  List<int> order; // çizim sırası (son = en üstte)
  final Set<int> _links = {};
  int hintsUsed = 0, shuffleCount = 0, elapsedSeconds = 0;
  final List<Map<String, dynamic>> _history = [];

  int get count => pieces.length;

  factory PuzzleEngine.create({
    required int cols,
    required int rows,
    required double cell,
    required double boardX,
    required double boardY,
    required double tableW,
    required double tableH,
    int seed = 1,
    bool scatter = true,
  }) {
    final rnd = Random(seed);
    final h = List.generate(
        rows, (_) => List.generate(max(cols - 1, 0), (_) => rnd.nextBool() ? 1 : -1));
    final v = List.generate(
        max(rows - 1, 0), (_) => List.generate(cols, (_) => rnd.nextBool() ? 1 : -1));
    final ps = <PuzzlePiece>[];
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final id = r * cols + c;
        final nb = <int>[];
        if (r > 0) nb.add(id - cols);
        if (c < cols - 1) nb.add(id + 1);
        if (r < rows - 1) nb.add(id + cols);
        if (c > 0) nb.add(id - 1);
        ps.add(PuzzlePiece(
          id: id,
          row: r,
          col: c,
          tx: boardX + c * cell,
          ty: boardY + r * cell,
          top: r > 0 ? -v[r - 1][c] : 0,
          right: c < cols - 1 ? h[r][c] : 0,
          bottom: r < rows - 1 ? v[r][c] : 0,
          left: c > 0 ? -h[r][c - 1] : 0,
          neighbors: nb,
        ));
      }
    }
    final e = PuzzleEngine._(
        cols: cols, rows: rows, cell: cell, boardX: boardX, boardY: boardY,
        tableW: tableW, tableH: tableH, seed: seed, pieces: ps);
    if (scatter) e.shuffle(Random(seed + 7), countIt: false, force: true);
    return e;
  }

  // ---------- bağımsız parça davranışı ----------
  // Parçalar hiçbir zaman otomatik grup oluşturmaz; her parça tek başına taşınır.
  int groupOf(int id) => id;
  bool areLinked(int a, int b) => false;
  List<int> members(int id) => [id];

  bool isPlaced(int id) {
    final p = pieces[id];
    return (p.x - p.tx).abs() < 0.5 && (p.y - p.ty).abs() < 0.5;
  }

  int get placedCount => [for (final p in pieces) if (isPlaced(p.id)) 1].length;
  bool get isComplete => placedCount == pieces.length;
  double get progress => placedCount / pieces.length;

  void setPosition(int id, double x, double y) {
    pieces[id].x = x;
    pieces[id].y = y;
  }

  void moveGroup(int id, double dx, double dy) {
    // Geriye dönük API adı korunur; yalnızca seçilen parça hareket eder.
    pieces[id].x += dx;
    pieces[id].y += dy;
  }

  void bringToFront(int id) {
    order = [...order.where((i) => i != id), id];
  }

  /// Yalnızca parçanın kendi hedefi için manyetik yakalama yapar.
  /// Komşuya göre hizalama veya otomatik grup bağlantısı yoktur.
  DropResult drop(int id, {required double snap}) {
    final p = pieces[id];
    final dx = p.tx - p.x;
    final dy = p.ty - p.y;
    final distance = sqrt(dx * dx + dy * dy);
    if (distance <= snap) {
      p.x = p.tx;
      p.y = p.ty;
      bringToFront(id);
      return const DropResult(true, 0);
    }
    return const DropResult(false, 0);
  }

  /// Grup sistemi kaldırıldığı için detach artık işlem yapmaz.
  void detach(int id) {}

  // Tekil parçaların mevcut konumlarına göre sınırlayıcı kutusu.
  // Shuffle çakışma kontrolü bu dikdörtgeni kullanır.
  List<double> _bbox(List<int> ids) {
    if (ids.isEmpty) return [0, 0, 0, 0];
    var left = double.infinity;
    var top = double.infinity;
    var right = double.negativeInfinity;
    var bottom = double.negativeInfinity;
    for (final id in ids) {
      final piece = pieces[id];
      if (piece.x < left) left = piece.x;
      if (piece.y < top) top = piece.y;
      if (piece.x + cell > right) right = piece.x + cell;
      if (piece.y + cell > bottom) bottom = piece.y + cell;
    }
    return [left, top, right, bottom];
  }

  // ---------- karıştırma ----------
  List<int> shuffle(Random rnd, {bool countIt = true, bool force = false}) {
    final groups = <List<int>>[
      for (var i = 0; i < pieces.length; i++) [i]
    ];
    final free = <List<int>>[
      for (final m in groups) if (force || !m.any(isPlaced)) m
    ]..shuffle(rnd);
    final board = [boardX, boardY, boardX + cols * cell, boardY + rows * cell];
    final occupied = <List<double>>[];
    final moved = <int>[];
    final pad = cell * 0.15;
    bool hit(List<double> a, List<double> b) =>
        a[0] < b[2] && a[2] > b[0] && a[1] < b[3] && a[3] > b[1];
    for (final m in free) {
      final bb = _bbox(m);
      final w = bb[2] - bb[0], h = bb[3] - bb[1];
      if (w + 2 * pad > tableW || h + 2 * pad > tableH) continue;
      var found = false;
      var nx = 0.0, ny = 0.0;
      for (var t = 0; t < 260 && !found; t++) {
        final x = pad + rnd.nextDouble() * (tableW - w - 2 * pad);
        final y = pad + rnd.nextDouble() * (tableH - h - 2 * pad);
        final r = [x, y, x + w, y + h];
        if (hit(r, board)) continue;
        if (t < 40) {
          final rp = [r[0] - pad, r[1] - pad, r[2] + pad, r[3] + pad];
          if (occupied.any((o) => hit(rp, o))) continue;
        }
        nx = x;
        ny = y;
        found = true;
      }
      if (!found) continue;
      final dx = nx - bb[0], dy = ny - bb[1];
      for (final i in m) {
        pieces[i].x += dx;
        pieces[i].y += dy;
      }
      occupied.add([nx, ny, nx + w, ny + h]);
      moved.addAll(m);
    }
    order = [...order]..shuffle(rnd);
    if (countIt) shuffleCount++;
    return moved;
  }

  // ---------- ipucu ----------
  HintResult? hint(Random rnd) {
    final cand = [for (final p in pieces) if (!isPlaced(p.id)) p.id];
    if (cand.isEmpty) return null;
    int score(int id) =>
        (members(id).length == 1 ? 2 : 0) +
        (pieces[id].neighbors.any(isPlaced) ? 1 : 0);
    final top = cand.map(score).reduce(max);
    final best = [for (final c in cand) if (score(c) == top) c];
    final id = best[rnd.nextInt(best.length)];
    final p = pieces[id];
    final fx = p.x, fy = p.y;
    detach(id);
    p.x = p.tx;
    p.y = p.ty;
    bringToFront(id);
    hintsUsed++;
    return HintResult(id, fx, fy);
  }

  // ---------- geri al ----------
  Map<String, dynamic> _snapshot() => {
        'pos': [for (final p in pieces) ...[p.x, p.y]],
        'links': _links.toList(),
        'order': [...order],
      };

  void checkpoint() {
    _history.add(_snapshot());
    if (_history.length > 80) _history.removeAt(0);
  }

  void popCheckpoint() {
    if (_history.isNotEmpty) _history.removeLast();
  }

  bool get canUndo => _history.isNotEmpty;

  bool undo() {
    if (_history.isEmpty) return false;
    final s = _history.removeLast();
    final pos = (s['pos'] as List).cast<double>();
    for (var i = 0; i < pieces.length; i++) {
      pieces[i].x = pos[2 * i];
      pieces[i].y = pos[2 * i + 1];
    }
    _links
      ..clear()
      ..addAll((s['links'] as List).cast<int>());
    order = (s['order'] as List).cast<int>().toList();
    return true;
  }

  // ---------- kayıt ----------
  Map<String, dynamic> toJson() => {
        'v': 1,
        'cols': cols,
        'rows': rows,
        'cell': cell,
        'boardX': boardX,
        'boardY': boardY,
        'tableW': tableW,
        'tableH': tableH,
        'seed': seed,
        'pos': [for (final p in pieces) ...[p.x, p.y]],
        'links': _links.toList(),
        'order': order,
        'hints': hintsUsed,
        'shuffles': shuffleCount,
        'elapsed': elapsedSeconds,
      };

  factory PuzzleEngine.fromJson(Map<String, dynamic> j) {
    final e = PuzzleEngine.create(
      cols: j['cols'] as int,
      rows: j['rows'] as int,
      cell: (j['cell'] as num).toDouble(),
      boardX: (j['boardX'] as num).toDouble(),
      boardY: (j['boardY'] as num).toDouble(),
      tableW: (j['tableW'] as num).toDouble(),
      tableH: (j['tableH'] as num).toDouble(),
      seed: j['seed'] as int,
      scatter: false,
    );
    final pos = (j['pos'] as List).cast<num>();
    for (var i = 0; i < e.pieces.length; i++) {
      e.pieces[i].x = pos[2 * i].toDouble();
      e.pieces[i].y = pos[2 * i + 1].toDouble();
    }
    e._links.addAll((j['links'] as List).cast<int>());
    e.order = (j['order'] as List).cast<int>().toList();
    e.hintsUsed = j['hints'] as int;
    e.shuffleCount = j['shuffles'] as int;
    e.elapsedSeconds = j['elapsed'] as int;
    return e;
  }
}
