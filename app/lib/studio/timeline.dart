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

  /// Grid the clips snap to when no other edge is near (100 ms, 1 s, a beat).
  final int snapMs;

  /// Second line of a track header (zone / group and its LEDs) and its colour.
  final String Function(int track)? trackInfo;
  final Color Function(int track)? trackColor;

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
    this.snapMs = 100,
    this.trackInfo,
    this.trackColor,
  });

  static const double rowH = 54, rulerH = 26, headW = 180, laneH = 18;

  /// Relay lanes on the outputs track.
  static int lanes(StudioProject p) {
    var top = 1;
    for (final c in p.clips) {
      if (c.kind == ClipKind.output) top = math.max(top, c.fx);
    }
    return top < 4 ? 4 : studioOutputs;
  }

  static double trackH(StudioProject p, int t) =>
      p.tracks[t].outputs ? math.max(rowH, lanes(p) * laneH + 6) : rowH;

  static double trackTop(StudioProject p, int t) {
    var y = rulerH;
    for (var i = 0; i < t; i++) {
      y += trackH(p, i);
    }
    return y;
  }

  @override
  State<Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<Timeline> {
  final _scroll = ScrollController();
  final _areaKey = GlobalKey();

  // Drag state.
  int _origStart = 0, _origDur = 0, _origTrack = 0, _origFx = 0;
  double _dx = 0, _dy = 0;

  StudioProject get p => widget.project;
  double get pps => widget.pxPerSec;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// A newly selected block that sits outside the visible part (for example
  /// one just added at the end of a long track) is scrolled into view, so
  /// adding an effect never looks like nothing happened (Mamfred 30.12).
  @override
  void didUpdateWidget(Timeline old) {
    super.didUpdateWidget(old);
    final id = widget.selectedId;
    if (id == null || id == old.selectedId) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(id));
  }

  void _reveal(String id) {
    if (!mounted || !_scroll.hasClients) return;
    StudioClip? clip;
    for (final c in p.clips) {
      if (c.id == id) clip = c;
    }
    if (clip == null) return;
    final pos = _scroll.position;
    final left = clip.startMs / 1000 * pps, right = clip.endMs / 1000 * pps;
    final viewL = pos.pixels, viewR = pos.pixels + pos.viewportDimension;
    if (left >= viewL && right <= viewR) return;
    final target = (right - pos.viewportDimension + 40).clamp(
      0.0,
      pos.maxScrollExtent,
    );
    final to = left < viewL || right - left > pos.viewportDimension
        ? math.max(0.0, left - 40)
        : target;
    _scroll.animateTo(
      to.clamp(0.0, pos.maxScrollExtent),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  int _msAt(double x) => (x / pps * 1000).round();

  /// Snap to other clip edges, the playhead and 0 (within 8 px), else to 0.1 s.
  int _snap(int ms, StudioClip self) {
    final edges = <int>[0, widget.posMs];
    for (final c in p.clips) {
      if (c.id == self.id) continue;
      edges
        ..add(c.startMs)
        ..add(c.endMs);
    }
    final tol = (8 / pps * 1000).round();
    int? best;
    for (final e in edges) {
      if ((e - ms).abs() <= tol &&
          (best == null || (e - ms).abs() < (best - ms).abs()))
        best = e;
    }
    final g = math.max(1, widget.snapMs);
    return best ?? (ms / g).round() * g;
  }

  int _trackAt(double y) {
    for (var t = 0; t < p.tracks.length; t++) {
      final top = Timeline.trackTop(p, t);
      if (y < top + Timeline.trackH(p, t)) return t;
    }
    return p.tracks.length - 1;
  }

  void _start(StudioClip c) {
    _origStart = c.startMs;
    _origDur = c.durMs;
    _origTrack = c.track;
    _origFx = c.fx;
    _dx = _dy = 0;
    widget.onSelect(c.id);
  }

  void _move(StudioClip c, DragUpdateDetails d) {
    _dx += d.delta.dx;
    _dy += d.delta.dy;
    c.startMs = math.max(0, _snap(_origStart + _msAt(_dx), c));
    final end = _snap(c.startMs + _origDur, c);
    if ((end - (c.startMs + _origDur)).abs() < 300 && end - _origDur >= 0)
      c.startMs = end - _origDur;
    if (c.kind == ClipKind.output) {
      // Relays stay on their track; up / down changes the relay.
      c.fx = (_origFx + (_dy / Timeline.laneH).round()).clamp(
        0,
        Timeline.lanes(p) - 1,
      );
    } else {
      final y = Timeline.trackTop(p, _origTrack) + Timeline.rowH / 2 + _dy;
      final t = _trackAt(y);
      if (!p.tracks[t].outputs) c.track = t;
    }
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
    final h = Timeline.trackTop(p, p.tracks.length);
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final rowA = cs.surface,
        rowB = dark ? const Color(0xFF202022) : const Color(0xFFFAFAFB);
    return SizedBox(
      height: h + 14,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Track headers: name, zone, eye.
          SizedBox(
            width: Timeline.headW,
            child: Column(
              children: [
                const SizedBox(height: Timeline.rulerH),
                for (var t = 0; t < p.tracks.length; t++)
                  Container(
                    height: Timeline.trackH(p, t),
                    padding: const EdgeInsets.only(left: 10),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: cs.outlineVariant),
                        right: BorderSide(color: cs.outlineVariant),
                      ),
                      color: cs.surface,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 4,
                          height: 28,
                          decoration: BoxDecoration(
                            color: widget.trackColor?.call(t) ?? cs.outline,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: InkWell(
                            onTap: () => widget.onTrackMenu(t),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.tracks[t].name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  widget.trackInfo?.call(t) ??
                                      zoneLabel(p.tracks[t].zone),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (!p.tracks[t].outputs)
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: tr('Mostrar / ocultar', 'Show / hide'),
                            icon: Icon(
                              p.tracks[t].visible
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 18,
                              color: cs.onSurfaceVariant,
                            ),
                            onPressed: () {
                              p.tracks[t].visible = !p.tracks[t].visible;
                              widget.onCommit();
                            },
                          ),
                      ],
                    ),
                  ),
              ],
            ),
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
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // Ruler: click or drag to move the playhead.
                      Positioned(
                        left: 0,
                        top: 0,
                        width: width,
                        height: Timeline.rulerH,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (d) => widget.onSeek(
                            math.max(0, _msAt(d.localPosition.dx)),
                          ),
                          onHorizontalDragUpdate: (d) => widget.onSeek(
                            math.max(0, _msAt(d.localPosition.dx)),
                          ),
                          child: CustomPaint(
                            painter: _RulerPainter(
                              pps,
                              cs.onSurfaceVariant,
                              cs.surface,
                              cs.outlineVariant,
                            ),
                          ),
                        ),
                      ),
                      for (var t = 0; t < p.tracks.length; t++)
                        Positioned(
                          left: 0,
                          top: Timeline.trackTop(p, t),
                          width: width,
                          height: Timeline.trackH(p, t),
                          child: DragTarget<PaletteItem>(
                            onAcceptWithDetails: (d) {
                              final box =
                                  _areaKey.currentContext!.findRenderObject()
                                      as RenderBox;
                              final local = box.globalToLocal(d.offset);
                              final g = math.max(1, widget.snapMs);
                              widget.onDrop(
                                d.data,
                                t,
                                math.max(0, (_msAt(local.dx) / g).round() * g),
                              );
                            },
                            builder: (context, cand, _) => GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (d) {
                                widget.onSelect(null);
                                widget.onSeek(
                                  math.max(0, _msAt(d.localPosition.dx)),
                                );
                              },
                              child: Container(
                                decoration: BoxDecoration(
                                  color: cand.isNotEmpty
                                      ? fox.withValues(alpha: 0.12)
                                      : (t.isEven ? rowA : rowB),
                                  border: Border(
                                    bottom: BorderSide(
                                      color: cs.outlineVariant,
                                    ),
                                  ),
                                ),
                                child: p.tracks[t].outputs
                                    ? CustomPaint(
                                        painter: _LanePainter(
                                          Timeline.lanes(p),
                                          cs.outlineVariant,
                                          cs.onSurfaceVariant,
                                        ),
                                      )
                                    : null,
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
                        child: IgnorePointer(child: Container(color: fox)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _clip(StudioClip c) {
    final sel = c.id == widget.selectedId;
    final hidden = !p.tracks[c.track].visible;
    final left = c.startMs / 1000 * pps,
        w = math.max(6.0, c.durMs / 1000 * pps);
    ui.Image? thumb;
    if (c.kind == ClipKind.effect) thumb = widget.fxThumbs[c.fx];
    if (c.kind == ClipKind.image) thumb = widget.imageThumbs[c.imageId];
    if (c.kind == ClipKind.design) thumb = widget.designThumbs[c.id];
    final name = switch (c.kind) {
      ClipKind.effect => effectLabel(c.name),
      ClipKind.image => p.image(c.imageId)?.name ?? '?',
      ClipKind.color => tr('Color', 'Colour'),
      ClipKind.paint => tr('Pintura', 'Painting'),
      ClipKind.output =>
        w > 70 ? '${tr('Relé', 'Relay')} ${c.fx + 1}' : 'R${c.fx + 1}',
      ClipKind.design => designLabel(c),
    };
    final label = c.sound ? '🎤 $name' : name;
    final colors = clipColors(c);
    final out = p.tracks[c.track].outputs;
    final top = out
        ? Timeline.trackTop(p, c.track) +
              3 +
              c.fx.clamp(0, Timeline.lanes(p) - 1) * Timeline.laneH
        : Timeline.trackTop(p, c.track) + 5;
    return Positioned(
      left: left,
      top: top,
      width: w,
      height: out ? Timeline.laneH - 2 : Timeline.rowH - 10,
      child: Opacity(
        opacity: hidden ? 0.35 : 1,
        child: Stack(
          children: [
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
                      borderRadius: BorderRadius.circular(out ? 4 : 7),
                      border: Border.all(
                        color: sel ? fox : Colors.black26,
                        width: sel ? 2 : 0.5,
                      ),
                      boxShadow: sel
                          ? [
                              BoxShadow(
                                color: fox.withValues(alpha: 0.35),
                                blurRadius: 6,
                              ),
                            ]
                          : null,
                      gradient: colors == null
                          ? null
                          : LinearGradient(colors: colors),
                      color: colors == null ? const Color(0xFF2A2A2C) : null,
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (thumb != null)
                          CustomPaint(
                            painter: _StripPainter(
                              thumb,
                              // Effect strips show 6 s at normal speed: repeat
                              // them along the clip. Pictures fill the clip.
                              c.kind == ClipKind.effect
                                  ? 6 *
                                        pps /
                                        ((0.1 + c.speed / 128) /
                                            (0.1 + 128 / 128))
                                  : c.kind == ClipKind.design
                                  ? w
                                  : w / c.repeat,
                            ),
                          ),
                        // Fades as dark ramps.
                        CustomPaint(
                          painter: _FadePainter(
                            c.fadeInMs / 1000 * pps,
                            c.fadeOutMs / 1000 * pps,
                          ),
                        ),
                        Align(
                          alignment: out
                              ? Alignment.centerLeft
                              : Alignment.topLeft,
                          child: Container(
                            margin: EdgeInsets.all(out ? 1 : 3),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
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
                      ? Center(
                          child: Container(
                            width: 3,
                            height: 18,
                            color: Colors.white70,
                          ),
                        )
                      : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  final double pps;
  final Color color, bg, line;
  _RulerPainter(this.pps, this.color, this.bg, this.line);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    canvas.drawLine(
      Offset(0, size.height - 0.5),
      Offset(size.width, size.height - 0.5),
      Paint()..color = line,
    );
    final tick = Paint()..color = color.withValues(alpha: 0.5);
    // Label every 1, 2, 5 or 10 s depending on the zoom.
    final step = pps >= 60
        ? 1
        : pps >= 30
        ? 2
        : pps >= 12
        ? 5
        : 10;
    for (var s = 0; s * pps < size.width; s++) {
      final x = s * pps;
      final major = s % step == 0;
      canvas.drawLine(
        Offset(x, size.height - (major ? 10 : 4)),
        Offset(x, size.height),
        tick,
      );
      if (major) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}',
            style: TextStyle(fontSize: 10, color: color),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 3, 2));
      }
    }
  }

  @override
  bool shouldRepaint(_RulerPainter old) => old.pps != pps || old.bg != bg;
}

/// Thin lines and names of the relay lanes.
class _LanePainter extends CustomPainter {
  final int lanes;
  final Color line, text;
  _LanePainter(this.lanes, this.line, this.text);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = line.withValues(alpha: 0.6);
    for (var k = 1; k < lanes; k++) {
      final y = 3 + k * Timeline.laneH - 1;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(_LanePainter old) =>
      old.lanes != lanes || old.line != line;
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
        p,
      );
    }
    if (outPx > 1) {
      canvas.drawPath(
        Path()
          ..moveTo(size.width, 0)
          ..lineTo(size.width - math.min(outPx, size.width), 0)
          ..lineTo(size.width, size.height)
          ..close(),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_FadePainter old) =>
      old.inPx != inPx || old.outPx != outPx;
}

/// A clip's colour strip, repeated every [tile] pixels.
class _StripPainter extends CustomPainter {
  final ui.Image image;
  final double tile;
  _StripPainter(this.image, this.tile);

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final paint = Paint()..filterQuality = FilterQuality.medium;
    final step = tile.clamp(8.0, 100000.0);
    for (var x = 0.0; x < size.width; x += step) {
      canvas.drawImageRect(
        image,
        src,
        Rect.fromLTWH(x, 0, step, size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_StripPainter old) =>
      old.image != image || old.tile != tile;
}
