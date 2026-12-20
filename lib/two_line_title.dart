import 'package:flutter/material.dart';

/// Título en dos líneas: la primera queda fija con lo que entra; lo que sigue
/// va a la segunda. Si tampoco entra ahí, la segunda línea se desplaza sola
/// (solo esa parte, desde donde empieza hasta el final del texto), hace una
/// pausa y vuelve al principio.
class TwoLineTitle extends StatelessWidget {
  final String text;
  final TextStyle? style;
  const TwoLineTitle(this.text, {super.key, this.style});

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style.merge(style);
    final scale = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth;
      if (!width.isFinite || width <= 0 || text.isEmpty) {
        return Text(text, style: style, maxLines: 2, overflow: TextOverflow.ellipsis);
      }
      final tp = TextPainter(
        text: TextSpan(text: text, style: base),
        textDirection: dir,
        textScaler: scale,
      )..layout(maxWidth: width);
      final lines = tp.computeLineMetrics();
      if (lines.length <= 1) {
        tp.dispose();
        return Text(text, style: style, maxLines: 1, softWrap: false);
      }
      var end = tp.getLineBoundary(const TextPosition(offset: 0)).end;
      tp.dispose();
      if (end <= 0 || end >= text.length) {
        return Text(text, style: style, maxLines: 2, overflow: TextOverflow.ellipsis);
      }
      final first = text.substring(0, end).trimRight();
      final rest = text.substring(end).trimLeft();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(first, style: style, maxLines: 1, softWrap: false, overflow: TextOverflow.clip),
          _MarqueeLine(text: rest, style: base, width: width, scale: scale, dir: dir),
        ],
      );
    });
  }
}

class _MarqueeLine extends StatefulWidget {
  final String text;
  final TextStyle style;
  final double width;
  final TextScaler scale;
  final TextDirection dir;
  const _MarqueeLine(
      {required this.text,
      required this.style,
      required this.width,
      required this.scale,
      required this.dir});

  @override
  State<_MarqueeLine> createState() => _MarqueeLineState();
}

class _MarqueeLineState extends State<_MarqueeLine> with SingleTickerProviderStateMixin {
  static const _pxPerSecond = 30.0;
  static const _pause = Duration(milliseconds: 1500);

  AnimationController? _ctrl;
  Animation<double>? _anim;
  double _overflow = 0; // cuánto se pasa del ancho
  double _height = 0;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  void didUpdateWidget(covariant _MarqueeLine old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text ||
        old.width != widget.width ||
        old.style != widget.style ||
        old.scale != widget.scale) {
      _measure();
    }
  }

  void _measure() {
    final tp = TextPainter(
      text: TextSpan(text: widget.text, style: widget.style),
      textDirection: widget.dir,
      textScaler: widget.scale,
      maxLines: 1,
    )..layout();
    final over = tp.width - widget.width;
    _height = tp.height;
    tp.dispose();
    _overflow = over > 1 ? over + 4 : 0;
    _ctrl?.dispose();
    _ctrl = null;
    _anim = null;
    if (_overflow <= 0) return;
    // Pausa al principio → avanza hasta ver el final → pausa → vuelve.
    final move = Duration(milliseconds: (_overflow / _pxPerSecond * 1000).round());
    final total = _pause + move + _pause;
    final c = AnimationController(vsync: this, duration: total);
    final t = total.inMilliseconds.toDouble();
    _anim = TweenSequence<double>([
      TweenSequenceItem(tween: ConstantTween(0.0), weight: _pause.inMilliseconds / t),
      TweenSequenceItem(
          tween: Tween(begin: 0.0, end: 1.0).chain(CurveTween(curve: Curves.easeInOut)),
          weight: move.inMilliseconds / t),
      TweenSequenceItem(tween: ConstantTween(1.0), weight: _pause.inMilliseconds / t),
    ]).animate(c);
    _ctrl = c..repeat();
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final line = Text(widget.text,
        style: widget.style, maxLines: 1, softWrap: false, textScaler: widget.scale);
    final anim = _anim;
    if (anim == null) return line;
    return SizedBox(
      width: widget.width,
      height: _height,
      child: ClipRect(
        child: OverflowBox(
          alignment: AlignmentDirectional.centerStart,
          minWidth: 0,
          maxWidth: double.infinity,
          child: AnimatedBuilder(
            animation: anim,
            builder: (context, child) => Transform.translate(
              offset: Offset(
                  (widget.dir == TextDirection.rtl ? 1 : -1) * _overflow * anim.value, 0),
              child: child,
            ),
            child: line,
          ),
        ),
      ),
    );
  }
}
