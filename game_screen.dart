import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/puzzle_persistence.dart';
import '../engine/piece_geometry.dart';
import '../engine/puzzle_engine.dart';
import 'landscape_image.dart';

class PuzzleGameScreen extends StatefulWidget {
  const PuzzleGameScreen({super.key, required this.cols, required this.rows, required this.newGame, this.imageAsset});
  final int cols, rows;
  final bool newGame;
  final String? imageAsset;
  @override
  State<PuzzleGameScreen> createState() => _PuzzleGameScreenState();
}

class _PuzzleGameScreenState extends State<PuzzleGameScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  PuzzleEngine? engine;
  ui.Image? image;
  String? _resumeAsset;
  final Map<int, Path> _geo = {};
  double zoom = 1;
  Offset off = Offset.zero;
  Size area = Size.zero;
  bool _initStarted = false, _paused = false, _doneShown = false, _detached = false;
  final Map<int, Offset> _ptrs = {};
  int? dragId;
  Offset? dragOrigin;
  double _dragMoved = 0;
  bool _panning = false;
  bool _scrollingTray = false;
  double trayOffset = 0;
  double trayStart = 0;
  double? _pinchDist;
  Offset? _pinchFocal;
  Timer? _saveT, _clock;
  late final AnimationController _ac;
  Map<int, Offset> animDelta = {};
  final Random _rnd = Random();

  double get _fit => min(area.width / engine!.tableW, area.height / engine!.tableH);
  double get scale => _fit * zoom;
  double get animT => Curves.easeOutCubic.transform(_ac.value);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ac = AnimationController(vsync: this, duration: const Duration(milliseconds: 220))
      ..addListener(() {
        if (_ac.isCompleted) animDelta = {};
        if (mounted) setState(() {});
      });
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      final e = engine;
      if (e != null && !_paused && !e.isComplete && mounted) setState(() => e.elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveNow();
    _saveT?.cancel();
    _clock?.cancel();
    _ac.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) _saveNow();
  }

  Future<void> _init(Size a) async {
    area = a;
    final saved = widget.newGame ? null : await PuzzlePersistence.load();
    _resumeAsset = saved?['imageAsset'] as String?;
    final img = await _loadPuzzleImage(
      cols: saved == null ? widget.cols : (saved['cols'] as num).toInt(),
      rows: saved == null ? widget.rows : (saved['rows'] as num).toInt(),
    );
    PuzzleEngine e;
    if (saved != null) {
      e = PuzzleEngine.fromJson(saved);
      final v = saved['view'] as Map<String, dynamic>?;
      engine = e;
      if (v != null) {
        zoom = (v['zoom'] as num).toDouble();
        off = Offset((v['ox'] as num).toDouble(), (v['oy'] as num).toDouble());
      } else {
        _center();
      }
    } else {
      final cell = min(a.width / (widget.cols + 1.35), a.height / (widget.rows + 2.55));
      final bx = (a.width - widget.cols * cell) / 2;
      final by = cell * 0.08;
      e = PuzzleEngine.create(
        cols: widget.cols, rows: widget.rows, cell: cell,
        boardX: bx, boardY: by,
        tableW: a.width, tableH: a.height,
        seed: DateTime.now().millisecondsSinceEpoch % 1000000,
        scatter: false,
      );
      engine = e;
      trayStart = by + widget.rows * cell + cell * 0.34;
      for (var i = 0; i < e.pieces.length; i++) {
        final p = e.pieces[i];
        p.x = cell * 0.12 + (i % 5) * cell * 1.04;
        p.y = trayStart + (i ~/ 5) * cell * 1.04;
      }
      _center();
    }
    trayStart = e.boardY + e.rows * e.cell + e.cell * 0.34;
    image = img;
    if (mounted) setState(() {});
    _saveNow();
  }


  Future<ui.Image> _loadPuzzleImage({int? cols, int? rows}) async {
    final asset = widget.imageAsset ?? _resumeAsset;
    final imageCols = cols ?? widget.cols;
    final imageRows = rows ?? widget.rows;
    if (asset == null) return generateLandscape(imageCols * 200, imageRows * 200);
    try {
      final data = await rootBundle.load(asset);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(),
          targetWidth: imageCols * 220, targetHeight: imageRows * 220);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } catch (_) {
      return generateLandscape(imageCols * 200, imageRows * 200);
    }
  }

  void _center() {
    off = Offset((area.width - engine!.tableW * _fit) / 2, (area.height - engine!.tableH * _fit) / 2);
  }

  Path pathFor(PuzzlePiece p) =>
      _geo.putIfAbsent(p.id, () => PieceGeometry.build(p, engine!.cell));

  // ---------- kayıt ----------
  void _scheduleSave() {
    _saveT?.cancel();
    _saveT = Timer(const Duration(milliseconds: 300), _saveNow);
  }

  void _saveNow() {
    final e = engine;
    if (e == null || image == null) return;
    if (e.isComplete) {
      PuzzlePersistence.clear();
      return;
    }
    final j = e.toJson();
    j['view'] = {'zoom': zoom, 'ox': off.dx, 'oy': off.dy};
    j['imageAsset'] = widget.imageAsset ?? _resumeAsset;
    PuzzlePersistence.save(j);
  }

  // ---------- animasyonlu işlem ----------
  void _animate(void Function() action, {int ms = 220}) {
    final e = engine!;
    final before = {for (final p in e.pieces) p.id: Offset(p.x, p.y)};
    action();
    final d = <int, Offset>{};
    for (final p in e.pieces) {
      final o = before[p.id]! - Offset(p.x, p.y);
      if (o.distance > 0.5) d[p.id] = o;
    }
    animDelta = d;
    _ac.duration = Duration(milliseconds: ms);
    _ac.forward(from: 0);
    setState(() {});
    _scheduleSave();
    _checkDone();
  }

  void _checkDone() {
    final e = engine!;
    if (e.isComplete && !_doneShown) {
      _doneShown = true;
      PuzzlePersistence.clear();
      Future.delayed(const Duration(milliseconds: 600), () {
        if (!mounted) return;
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (c) => Dialog(
            backgroundColor: const Color(0xFF151F36),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26), side: const BorderSide(color: Color(0xFF8D692C))),
            child: Padding(padding: const EdgeInsets.fromLTRB(22, 26, 22, 22), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 76, height: 76, decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0x22FFBD36), border: Border.all(color: const Color(0xFFFFBD36), width: 2)), child: const Icon(Icons.emoji_events_rounded, color: Color(0xFFFFC84D), size: 46)),
              const SizedBox(height: 15), const Text('Tebrikler!', style: TextStyle(fontSize: 27, fontWeight: FontWeight.w900)),
              const SizedBox(height: 5), const Text('Bulmacayı başarıyla tamamladın.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFAAB5CB))),
              const SizedBox(height: 20),
              Row(children: [Expanded(child: _resultStat(Icons.timer_outlined, 'Süre', _fmt(e.elapsedSeconds))), const SizedBox(width: 8), Expanded(child: _resultStat(Icons.extension, 'Parça', '${e.count}')), const SizedBox(width: 8), Expanded(child: _resultStat(Icons.star, 'İpucu', '${e.hintsUsed}'))]),
              const SizedBox(height: 22), SizedBox(width: double.infinity, height: 49, child: FilledButton(onPressed: () { Navigator.pop(c); Navigator.pop(context); }, style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFFBD36), foregroundColor: Colors.black, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15))), child: const Text('Ana Menüye Dön', style: TextStyle(fontWeight: FontWeight.w900)))),
            ])),
          ),
        );
      });
    }
  }

  String _fmt(int s) => '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

  // ---------- dokunma ----------
  int? _hit(Offset screen) {
    final e = engine!;
    var t = (screen - off) / scale;
    if (t.dy >= trayStart) t = t + Offset(0, trayOffset);
    for (final id in e.order.reversed) {
      final p = e.pieces[id];
      if (pathFor(p).contains(t - Offset(p.x, p.y))) return id;
    }
    for (final id in e.order.reversed) {
      final p = e.pieces[id];
      if (Rect.fromLTWH(p.x, p.y, e.cell, e.cell).inflate(e.cell * 0.1).contains(t)) return id;
    }
    return null;
  }

  void _down(PointerDownEvent ev) {
    final e = engine;
    if (e == null || _paused) return;
    _ptrs[ev.pointer] = ev.localPosition;
    if (_ptrs.length == 1) {
      final id = _hit(ev.localPosition);
      if (id != null) {
        e.checkpoint();
        e.bringToFront(id);
        dragId = id;
        dragOrigin = Offset(e.pieces[id].x, e.pieces[id].y);
        _dragMoved = 0;
        _detached = false;
        if (e.pieces[id].y >= trayStart) e.pieces[id].y -= trayOffset;
      } else {
        _panning = true;
        _scrollingTray = ev.localPosition.dy >= off.dy + trayStart * scale;
      }
    } else if (_ptrs.length == 2) {
      _finishDrag();
      _panning = false;
      _pinchDist = null;
    }
    setState(() {});
  }

  void _move(PointerMoveEvent ev) {
    final e = engine;
    final old = _ptrs[ev.pointer];
    if (e == null || old == null) return;
    _ptrs[ev.pointer] = ev.localPosition;
    if (_ptrs.length >= 2) {
      final pts = _ptrs.values.take(2).toList();
      final dist = (pts[0] - pts[1]).distance;
      final focal = (pts[0] + pts[1]) / 2;
      if (_pinchDist != null && _pinchDist! > 0) {
        final z2 = (zoom * dist / _pinchDist!).clamp(0.6, 3.5).toDouble();
        final kk = z2 / zoom;
        off = focal - (focal - off) * kk + (focal - (_pinchFocal ?? focal));
        zoom = z2;
      }
      _pinchDist = dist;
      _pinchFocal = focal;
      setState(() {});
      return;
    }
    final d = ev.localPosition - old;
    if (dragId != null) {
      _dragMoved += d.distance;
      e.moveGroup(dragId!, d.dx / scale, d.dy / scale);
      setState(() {});
    } else if (_panning) {
      if (_scrollingTray) {
        final maxRows = (e.pieces.length / 5).ceil();
        final maxScroll = max(0.0, maxRows * e.cell * 1.04 - e.cell * 2.05);
        trayOffset = (trayOffset - d.dy / scale).clamp(0.0, maxScroll).toDouble();
      } else {
        off += d;
      }
      setState(() {});
    }
  }

  void _up(PointerEvent ev) {
    _ptrs.remove(ev.pointer);
    if (_ptrs.length < 2) {
      _pinchDist = null;
      _pinchFocal = null;
    }
    if (_ptrs.isEmpty) {
      _panning = false;
      _scrollingTray = false;
      _finishDrag();
      _scheduleSave();
    }
  }

  void _finishDrag() {
    final id = dragId;
    final e = engine;
    if (id == null || e == null) return;
    final piece = e.pieces[id];
    if (piece.y >= trayStart) piece.y += trayOffset;
    dragId = null;
    if (_dragMoved <= 4 && !_detached) {
      // Sürükleme başlamadan dokunma bırakıldıysa, kaydırılmış tepsi
      // koordinatını eski haline getir; parça yerinden sıçramasın.
      final origin = dragOrigin;
      if (origin != null) { piece.x = origin.dx; piece.y = origin.dy; }
      dragOrigin = null;
      e.popCheckpoint();
      setState(() {});
      return;
    }
    // Tahtadaki iki parçanın fiziksel alanı üst üste gelemez. Çakışan
    // bırakma reddedilir ve parça sürükleme başlangıcına geri döner.
    if (piece.y < trayStart) {
      final candidate = Rect.fromLTWH(piece.x, piece.y, e.cell, e.cell);
      final overlaps = e.pieces.any((other) => other.id != id && other.y < trayStart &&
          candidate.overlaps(Rect.fromLTWH(other.x, other.y, e.cell, e.cell)));
      if (overlaps) {
        final origin = dragOrigin;
        if (origin != null) { piece.x = origin.dx; piece.y = origin.dy; }
        dragOrigin = null;
        e.popCheckpoint();
        HapticFeedback.selectionClick();
        setState(() {});
        return;
      }
    }
    dragOrigin = null;
    DropResult? r;
    _animate(() => r = e.drop(id, snap: e.cell * 0.48), ms: 340);
    if (r != null && r!.snapped) {
      HapticFeedback.lightImpact();
      SystemSound.play(SystemSoundType.click);
    }
  }

  // ---------- butonlar ----------
  void _shuffleBtn() {
    final e = engine!;
    e.checkpoint();
    _animate(() {
      final ids = [for (final p in e.pieces) if (p.y >= trayStart) p.id]..shuffle(_rnd);
      for (var i = 0; i < ids.length; i++) {
        final p = e.pieces[ids[i]];
        p.x = e.cell * 0.12 + (i % 5) * e.cell * 1.04;
        p.y = trayStart + (i ~/ 5) * e.cell * 1.04;
      }
      e.shuffleCount++;
    }, ms: 350);
  }

  void _hintBtn() {
    final e = engine!;
    e.checkpoint();
    HintResult? h;
    _animate(() => h = e.hint(_rnd), ms: 500);
    if (h == null) {
      e.popCheckpoint();
    } else {
      HapticFeedback.lightImpact();
    }
  }

  void _undoBtn() {
    final e = engine!;
    if (!e.canUndo) return;
    _animate(() => e.undo(), ms: 250);
  }

  void _preview() {
    showDialog(
      context: context,
      builder: (c) => GestureDetector(
        onTap: () => Navigator.pop(c),
        child: Dialog.fullscreen(
          backgroundColor: const Color(0xEE0B1224),
          child: InteractiveViewer(
            minScale: 1,
            maxScale: 4,
            child: Center(child: RawImage(image: image, fit: BoxFit.contain)),
          ),
        ),
      ),
    );
  }

  Future<void> _pause() async {
    setState(() => _paused = true);
    _saveNow();
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (c) => Dialog(backgroundColor: const Color(0xFF151F36), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: const BorderSide(color: Color(0xFF34415F))), child: Padding(padding: const EdgeInsets.all(22), child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.pause_circle_filled_rounded, color: Color(0xFFFFBD36), size: 54), const SizedBox(height: 10), const Text('Oyun Duraklatıldı', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)), const SizedBox(height: 20),
        SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(c), style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFFBD36), foregroundColor: Colors.black), child: const Text('Oyuna Devam Et', style: TextStyle(fontWeight: FontWeight.w900)))),
        TextButton(onPressed: () { Navigator.pop(c); Navigator.pop(context); }, child: const Text('Ana Menüye Dön', style: TextStyle(color: Color(0xFFAAB5CB)))),
      ]))),
    );
    if (mounted) setState(() => _paused = false);
  }

  // ---------- arayüz ----------
  @override
  Widget build(BuildContext context) {
    final e = engine;
    return Scaffold(
      backgroundColor: const Color(0xFF0A1122),
      body: SafeArea(
        child: Column(children: [
          Container(
            margin: const EdgeInsets.fromLTRB(12, 7, 12, 9),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
            decoration: BoxDecoration(color: const Color(0xFF151F36), borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFF2B3956))),
            child: Row(children: [
              IconButton(icon: const Icon(Icons.arrow_back_ios_new, size: 19, color: Color(0xFFFFBD36)), onPressed: () => Navigator.pop(context)),
              IconButton(icon: const Icon(Icons.pause_circle_outline, size: 25, color: Color(0xFFFFBD36)), onPressed: e == null ? null : _pause),
              const Spacer(),
              Column(mainAxisSize: MainAxisSize.min, children: [
                Text(e == null ? '--:--' : _fmt(e.elapsedSeconds), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                const Text('SÜRE', style: TextStyle(color: Color(0xFFAAB5CB), fontSize: 9, letterSpacing: 1.2)),
              ]),
              const Spacer(),
              const Icon(Icons.extension_rounded, color: Color(0xFFFFBD36), size: 17),
              const SizedBox(width: 5),
              Text(e == null ? '—' : '${e.placedCount}/${e.count}', style: const TextStyle(color: Color(0xFFFFBD36), fontWeight: FontWeight.w900)),
              const SizedBox(width: 10),
            ]),
          ),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: e?.progress ?? 0, minHeight: 5, color: const Color(0xFFFFBD36), backgroundColor: const Color(0xFF26304D)))),
          Expanded(
            child: LayoutBuilder(builder: (ctx, cs) {
              if (!_initStarted) {
                _initStarted = true;
                _init(cs.biggest);
              }
              if (engine == null || image == null) {
                return const Center(child: CircularProgressIndicator());
              }
              area = cs.biggest;
              return ClipRect(
                child: Listener(
                  onPointerDown: _down,
                  onPointerMove: _move,
                  onPointerUp: _up,
                  onPointerCancel: _up,
                  child: CustomPaint(size: cs.biggest, painter: _BoardPainter(this)),
                ),
              );
            }),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 10, top: 6),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              _RoundBtn(Icons.shuffle, 'Karıştır', e == null ? null : _shuffleBtn),
              _RoundBtn(Icons.lightbulb_outline, 'İpucu', e == null ? null : _hintBtn, badge: e?.hintsUsed),
              _RoundBtn(Icons.visibility_outlined, 'Önizleme', e == null ? null : _preview),
              _RoundBtn(Icons.undo, 'Geri Al', e == null || !e.canUndo ? null : _undoBtn),
            ]),
          ),
        ]),
      ),
    );
  }
}

Widget _resultStat(IconData icon, String label, String value) => Container(padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 5), decoration: BoxDecoration(color: const Color(0xFF202D48), borderRadius: BorderRadius.circular(13)), child: Column(children: [Icon(icon, color: const Color(0xFFFFBD36), size: 20), const SizedBox(height: 5), Text(value, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)), Text(label, style: const TextStyle(color: Color(0xFFAAB5CB), fontSize: 10))]));

class _RoundBtn extends StatelessWidget {
  const _RoundBtn(this.icon, this.label, this.onTap, {this.badge});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final int? badge;
  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Material(
        color: Colors.transparent,
        child: InkResponse(
          onTap: onTap,
          radius: 36,
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2E3A66), Color(0xFF111833)]),
              border: Border.all(color: on ? const Color(0xFFF2B632) : const Color(0xFF3A4772), width: 2.5),
              boxShadow: on ? const [BoxShadow(color: Color(0x55F2B632), blurRadius: 16)] : null,
            ),
            child: Stack(alignment: Alignment.center, children: [
              Icon(icon, color: on ? const Color(0xFFFFD66B) : Colors.white24),
              if (badge != null && badge! > 0)
                Positioned(
                  top: 2,
                  right: 2,
                  child: CircleAvatar(radius: 9, backgroundColor: const Color(0xFFF2B632), child: Text('$badge', style: const TextStyle(fontSize: 10, color: Colors.black))),
                ),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 4),
      Text(label, style: TextStyle(fontSize: 12, color: on ? Colors.white : Colors.white38)),
    ]);
  }
}

class _BoardPainter extends CustomPainter {
  _BoardPainter(this.s);
  final _PuzzleGameScreenState s;

  @override
  void paint(Canvas canvas, Size size) {
    final e = s.engine!;
    final img = s.image!;
    canvas.save();
    canvas.translate(s.off.dx, s.off.dy);
    canvas.scale(s.scale);
    final br = Rect.fromLTWH(e.boardX, e.boardY, e.cols * e.cell, e.rows * e.cell);
    canvas.drawRRect(RRect.fromRectAndRadius(br.inflate(5), const Radius.circular(8)), Paint()..color = const Color(0xFF151D33));
    final src = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
    canvas.drawImageRect(img, src, br, Paint()..color = const Color.fromARGB(38, 255, 255, 255));

    final dragSet = s.dragId == null ? <int>{} : e.members(s.dragId!).toSet();
    final k = 1 - s.animT;
    void draw(int id, double lift) {
      final p = e.pieces[id];
      final ad = s.animDelta[id];
      final x = p.x + (ad == null ? 0 : ad.dx * k);
      final y = p.y + (ad == null ? 0 : ad.dy * k) - lift;
      final path = s.pathFor(p);
      canvas.save();
      canvas.translate(x, y);
      if (lift > 0) canvas.drawShadow(path, Colors.black, 8, true);
      canvas.save();
      canvas.clipPath(path, doAntiAlias: true);
      canvas.drawImageRect(
          img, src,
          Rect.fromLTWH(-(p.tx - e.boardX), -(p.ty - e.boardY), br.width, br.height),
          Paint()..filterQuality = FilterQuality.medium);
      canvas.restore();
      if (s.animDelta.containsKey(id)) {
        canvas.drawPath(path, Paint()..color = const Color(0x88FFCA58)..style = PaintingStyle.stroke..strokeWidth = 4..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
      }
      canvas.drawPath(path, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = const Color(0x66000000));
      canvas.restore();
    }

    // Parça tepsisi: iki satır görünür, dikey kaydırma ile devamı açılır.
    final trayRect = Rect.fromLTWH(0, s.trayStart, e.tableW, e.tableH - s.trayStart);
    canvas.drawRRect(RRect.fromRectAndRadius(trayRect, const Radius.circular(14)), Paint()..color = const Color(0xFF101A30));
    canvas.drawRRect(RRect.fromRectAndRadius(trayRect, const Radius.circular(14)), Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = const Color(0xFF34415F));
    for (final id in e.order) {
      if (dragSet.contains(id)) continue;
      final p = e.pieces[id];
      if (p.y < s.trayStart) draw(id, 0);
    }
    canvas.save();
    canvas.clipRect(trayRect);
    canvas.translate(0, -s.trayOffset);
    for (final id in e.order) {
      if (dragSet.contains(id)) continue;
      final p = e.pieces[id];
      if (p.y >= s.trayStart) draw(id, 0);
    }
    canvas.restore();
    final lift = 14 / s.scale;
    for (final id in e.order) {
      if (dragSet.contains(id)) draw(id, lift);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
