import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:pixelfox_core/pixelfox_core.dart';

import '../main.dart' show fox;
import 'studio_common.dart';

/// Multi-track timeline: one row per track, clips drawn with their real
/// colour pattern, drag to move (also to another track), drag the edges
/// to make a clip longer or shorter, drop effects from the palette.
class Timeline extends StatefulWidget {
  final StudioProject project;
  final int posMs;
  final double pxPerSec;
  final String? selectedId;
  final Map<int, ui.Image> fxThumbs;
  final Map<String, ui.Image> imageThumbs;

  /// Strips of designer clips (by clip id), drawn over the whole clip.
  final Map<String, ui.Image> designThumbs;
  final ValueChanged<String?> onSelect;
  final ValueChanged<int> onSeek;

  /// While dragging (no undo step yet).
  final VoidCallback onChanged;

  /// When a drag or drop is finished (one undo step).
  final VoidCallback onCommit;
  final void Function(PaletteItem item, int track, int ms) onDrop;
  final void Function(int track) onTrackMenu;

  const Timeline({
    super.key,
    required this.project,
    required this.posMs,
    required this.pxPerSec,
    required this.selectedId,
    required this.fxThumbs,
    required this.imageThumbs,
    this.designThumbs = const {},
    required this.onSelect,
    required this.onSeek,
    required this.onChanged,
    required this.onCommit,
    required this.onDrop,
    required this.onTrackMenu,
  });

  static const double rowH = 52, rulerH = 26, headW = 170;

  @override
  State<Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<Timeline> {
  final _scroll = ScrollController();
  final _areaKey = GlobalKey();

  // Drag state.
  int _origStart = 0, _origDur = 0, _origTrack = 0;
  double _dx = 0, _dy = 0;

  StudioProject get p => widget.project;
  double get pps => widget.pxPerSec;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  int _msAt(double x) => (x / pps * 1000).round();

  /// Snap to other clip edges, the playhead and 0 (within 8 px), else to 0.1 s.
  int _snap(int ms, StudioClip self) {
    final edges = <int>[0, widget.posMs];
    for (final c in p.clips) {
      if (c.id == self.id) continue;
      edges..add(c.startMs)..add(c.endMs);
    }
    final tol = (8 / pps * 1000).round();
    int? best;
    for (final e in edges) {
      if ((e - ms).abs() <= tol && (best == null || (e - ms).abs() < (best - ms).abs())) best = e;
    }
    return best ?? (ms / 100).round() * 100;
  }

  void _start(StudioClip c) {
    _origStart = c.startMs;
    _origDur = c.durMs;
    _origTrack = c.track;
    _dx = _dy = 0;
    widget.onSelect(c.id);
  }

  void _move(StudioClip c, DragUpdateDetails d) {
    _dx += d.delta.dx;
    _dy += d.delta.dy;
    c.startMs = math.max(0, _snap(_origStart + _msAt(_dx), c));
    final end = _snap(c.startMs + _origDur, c);
    if ((end - (c.startMs + _origDur)).abs() < 300 && end - _origDur >= 0) c.startMs = end - _origDur;
    c.track = (_origTrack + (_dy / Timeline.rowH).round()).clamp(0, p.tracks.length - 1);
    widget.onChanged();
  }

  void _left(StudioClip c, DragUpdateDetails d) {
    _dx += d.delta.dx;
    final end = _origStart + _origDur;
    final s = _snap(_origStart + _msAt(_dx), c).clamp(0, end - 200);
    c.startMs = s;
    c.durMs = end - s;
    widget.onChanged();
  }

  void _right(StudioClip c, DragUpdateDetails d) {
    _dx += d.delta.dx;
    final end = _snap(_origStart + _origDur + _msAt(_dx), c);
    c.durMs = math.max(200, end - c.startMs);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final lengthMs = math.max(p.lengthMs, 10000);
    final width = (lengthMs / 1000 + 30) * pps;
    final h = Timeline.rulerH + p.tracks.length * Timeline.rowH;
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: h + 14,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Track headers: name, zone, eye.
        SizedBox(
          width: Timeline.headW,
          child: Column(children: [
            const SizedBox(height: Timeline.rulerH),
            for (var t = 0; t < p.tracks.length; t++)
              Container(
                height: Timeline.rowH,
                padding: const EdgeInsets.only(left: 8),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.06))),
                  color: t.isEven ? const Color(0xFF1C1815) : const Color(0xFF191513),
                ),
                child: Row(children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => widget.onTrackMenu(t),
                      child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.tracks[t].name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text(zoneLabel(p.tracks[t].zone),
                                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                          ]),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: tr('Mostrar / ocultar', 'Show / hide'),
                    icon: Icon(p.tracks[t].visible ? Icons.visibility : Icons.visibility_off, size: 18),
                    onPressed: () {
                      p.tracks[t].visible = !p.tracks[t].visible;
                      widget.onCommit();
                    },
                  ),
                ]),
              ),
          ]),
        ),
        Expanded(
          child: Scrollbar(
            controller: _scroll,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                key: _areaKey,
                width: width,
                height: h,
                child: Stack(clipBehavior: Clip.none, children: [
                  // Ruler: click or drag to move the playhead.
                  Positioned(
                    left: 0,
                    top: 0,
                    width: width,
                    height: Timeline.rulerH,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (d) => widget.onSeek(math.max(0, _msAt(d.localPosition.dx))),
                      onHorizontalDragUpdate: (d) => widget.onSeek(math.max(0, _msAt(d.localPosition.dx))),
                      child: CustomPaint(painter: _RulerPainter(pps, cs.onSurfaceVariant)),
                    ),
                  ),
                  for (var t = 0; t < p.tracks.length; t++)
                    Positioned(
                      left: 0,
                      top: Timeline.rulerH + t * Timeline.rowH,
                      width: width,
                      height: Timeline.rowH,
                      child: DragTarget<PaletteItem>(
                        onAcceptWithDetails: (d) {
                          final box = _areaKey.currentContext!.findRenderObject() as RenderBox;
                          final local = box.globalToLocal(d.offset);
                          widget.onDrop(d.data, t, math.max(0, (_msAt(local.dx) / 100).round() * 100));
                        },
                        builder: (context, cand, _) => GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (d) {
                            widget.onSelect(null);
                            widget.onSeek(math.max(0, _msAt(d.localPosition.dx)));
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              color: cand.isNotEmpty
                                  ? fox.withValues(alpha: 0.18)
                                  : (t.isEven ? const Color(0xFF181412) : const Color(0xFF151210)),
                              border: Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.06))),
                            ),
                          ),
                        ),
                      ),
                    ),
                  for (final c in p.clips)
                    if (c.track >= 0 && c.track < p.tracks.length) _clip(c),
                  // Playhead.
                  Positioned(
                    left: widget.posMs / 1000 * pps - 1,
                    top: 0,
                    width: 2,
                    height: h,
                    child: IgnorePointer(child: Container(color: Colors.white)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _clip(StudioClip c) {
    final sel = c.id == widget.selectedId;
    final hidden = !p.tracks[c.track].visible;
    final left = c.startMs / 1000 * pps, w = math.max(6.0, c.durMs / 1000 * pps);
    ui.Image? thumb;
    if (c.kind == ClipKind.effect) thumb = widget.fxThumbs[c.fx];
    if (c.kind == ClipKind.image) thumb = widget.imageThumbs[c.imageId];
    if (c.kind == ClipKind.design) thumb = widget.designThumbs[c.id];
    final label = switch (c.kind) {
      ClipKind.effect => effectLabel(c.name),
      ClipKind.image => p.image(c.imageId)?.name ?? '?',
      ClipKind.color => tr('Color', 'Colour'),
      ClipKind.paint => tr('Pintura', 'Painting'),
      ClipKind.output => '${tr('Relé', 'Relay')} ${c.fx + 1} ${tr('encendido', 'on')}',
      ClipKind.design => designLabel(c),
    };
    final colors = clipColors(c);
    return Positioned(
      left: left,
      top: Timeline.rulerH + c.track * Timeline.rowH + 4,
      width: w,
      height: Timeline.rowH - 8,
      child: Opacity(
        opacity: hidden ? 0.35 : 1,
        child: Stack(children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => widget.onSelect(c.id),
              onPanStart: (_) => _start(c),
              onPanUpdate: (d) => _move(c, d),
              onPanEnd: (_) => widget.onCommit(),
              child: MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: sel ? Colors.white : Colors.black54, width: sel ? 2 : 1),
                    gradient: colors == null ? null : LinearGradient(colors: colors),
                    color: colors == null ? const Color(0xFF2A2420) : null,
                  ),
                  child: Stack(fit: StackFit.expand, children: [
                    if (thumb != null)
                      CustomPaint(
                        painter: _StripPainter(
                          thumb,
                          // Effect strips show 6 s at normal speed: repeat
                          // them along the clip. Pictures fill the clip.
                          c.kind == ClipKind.effect
                              ? 6 * pps / ((0.1 + c.speed / 128) / (0.1 + 128 / 128))
                              : c.kind == ClipKind.design
                                  ? w
                                  : w / c.repeat,
                        ),
                      ),
                    // Fades as dark ramps.
                    CustomPaint(painter: _FadePainter(c.fadeInMs / 1000 * pps, c.fadeOutMs / 1000 * pps)),
                    Align(
                      alignment: Alignment.topLeft,
                      child: Container(
                        margin: const EdgeInsets.all(3),
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
                        child: Text(label,
                            maxLines: 1,
                            overflow: TextOverflow.clip,
                            style: const TextStyle(fontSize: 11, color: Colors.white)),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
          // Edge handles.
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 8,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeLeftRight,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (_) => _start(c),
                onHorizontalDragUpdate: (d) => _left(c, d),
                onHorizontalDragEnd: (_) => widget.onCommit(),
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: 8,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeLeftRight,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (_) => _start(c),
                onHorizontalDragUpdate: (d) => _right(c, d),
                onHorizontalDragEnd: (_) => widget.onCommit(),
                child: sel
                    ? Center(child: Container(width: 3, height: 18, color: Colors.white70))
                    : null,
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  final double pps;
  final Color color;
  _RulerPainter(this.pps, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF110E0C));
    final tick = Paint()..color = color.withValues(alpha: 0.5);
    // Label every 1, 2, 5 or 10 s depending on the zoom.
    final step = pps >= 60 ? 1 : pps >= 30 ? 2 : pps >= 12 ? 5 : 10;
    for (var s = 0; s * pps < size.width; s++) {
      final x = s * pps;
      final major = s % step == 0;
      canvas.drawLine(Offset(x, size.height - (major ? 10 : 4)), Offset(x, size.height), tick);
      if (major) {
        final tp = TextPainter(
          text: TextSpan(text: '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}', style: TextStyle(fontSize: 10, color: color)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 3, 2));
      }
    }
  }

  @override
  bool shouldRepaint(_RulerPainter old) => old.pps != pps;
}

class _FadePainter extends CustomPainter {
  final double inPx, outPx;
  _FadePainter(this.inPx, this.outPx);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = Colors.black.withValues(alpha: 0.55);
    if (inPx > 1) {
      canvas.drawPath(
          Path()
            ..moveTo(0, 0)
            ..lineTo(math.min(inPx, size.width), 0)
            ..lineTo(0, size.height)
            ..close(),
          p);
    }
    if (outPx > 1) {
      canvas.drawPath(
          Path()
            ..moveTo(size.width, 0)
            ..lineTo(size.width - math.min(outPx, size.width), 0)
            ..lineTo(size.width, size.height)
            ..close(),
          p);
    }
  }

  @override
  bool shouldRepaint(_FadePainter old) => old.inPx != inPx || old.outPx != outPx;
}

/// A clip's colour strip, repeated every [tile] pixels.
class _StripPainter extends CustomPainter {
  final ui.Image image;
  final double tile;
  _StripPainter(this.image, this.tile);

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    final paint = Paint()..filterQuality = FilterQuality.medium;
    final step = tile.clamp(8.0, 100000.0);
    for (var x = 0.0; x < size.width; x += step) {
      canvas.drawImageRect(image, src, Rect.fromLTWH(x, 0, step, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_StripPainter old) => old.image != image || old.tile != tile;
}
