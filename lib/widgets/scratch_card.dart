import 'package:flutter/material.dart';

/// Callback invoked when the scratch area is fully revealed.
///
/// This is called after the widget detects that the scratched
/// percentage meets or exceeds [ScratchCard.revealThreshold].
typedef RevealCallback = void Function();

/// A widget that provides a scratch-card (eraser) effect over [child].
///
/// Place any widget under the scratch layer via [child]; users can
/// scratch the cover using touch/pointer input. The widget supports
/// configurable [brushSize], [coverColor], and automatic reveal when the
/// scratched area exceeds [revealThreshold].
class ScratchCard extends StatefulWidget {
  /// The content beneath the scratch layer that will be revealed.
  final Widget child; // The content revealed beneath the scratch layer

  /// Diameter of the eraser/brush in logical pixels. Defaults to 40.0.
  final double brushSize;

  /// The color of the cover layer that will be scratched away.
  final Color coverColor;

  /// Fraction (0.0 - 1.0) of area that must be scratched to auto-reveal.
  final double revealThreshold; // fraction (0..1) to auto-reveal

  /// Optional callback invoked when the card becomes fully revealed.
  final RevealCallback? onRevealed;

  /// Grid cell size used for estimating percent scratched (internal).
  final double gridCellSize; // coarse grid cell size used to estimate percent

  /// Creates a [ScratchCard].
  ///
  /// [child] must not be null. [brushSize] controls how large each scratch
  /// stroke is, and [revealThreshold] (0..1) sets the auto-reveal threshold.
  const ScratchCard({
    super.key,
    required this.child,
    this.brushSize = 40.0,
    this.coverColor = const Color(0xFFBDBDBD),
    this.revealThreshold = 0.6,
    this.onRevealed,
    this.gridCellSize = 8.0,
  });

  @override
  State<ScratchCard> createState() => _ScratchCardState();
}

class _ScratchCardState extends State<ScratchCard>
    with SingleTickerProviderStateMixin {
  final List<Offset> _points = [];

  // coarse grid to estimate percent scratched
  late int _cols;
  late int _rows;
  late List<int> _grid; // 0 or 1 per cell
  int _scratched = 0;
  Size _lastSize = Size.zero;

  late AnimationController _revealController;
  bool _isRevealing = false;
  bool _fullyRevealed = false;

  @override
  void initState() {
    super.initState();
    _revealController =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 600),
          )
          ..addListener(() => setState(() {}))
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) {
              _fullyRevealed = true;
              widget.onRevealed?.call();
            }
          });
  }

  @override
  void dispose() {
    _revealController.dispose();
    super.dispose();
  }

  void _initGridIfNeeded(Size size) {
    if (_lastSize == size) return;
    _lastSize = size;
    _cols = (size.width / widget.gridCellSize).ceil().clamp(1, 1000);
    _rows = (size.height / widget.gridCellSize).ceil().clamp(1, 1000);
    _grid = List<int>.filled(_cols * _rows, 0);
    _scratched = 0;
  }

  void _addPoint(Offset p, Size size) {
    if (_isRevealing || _fullyRevealed) return;
    setState(() {
      _points.add(p);
      _markGridForPoint(p, size);
    });
  }

  void _endStroke() {
    if (_isRevealing || _fullyRevealed) return;
    setState(() {
      _points.add(Offset.infinite);
    });
  }

  void _markGridForPoint(Offset p, Size size) {
    final radius = widget.brushSize / 2;
    final left = (p.dx - radius).clamp(0.0, size.width);
    final right = (p.dx + radius).clamp(0.0, size.width);
    final top = (p.dy - radius).clamp(0.0, size.height);
    final bottom = (p.dy + radius).clamp(0.0, size.height);

    final x0 = (left / widget.gridCellSize).floor();
    final x1 = (right / widget.gridCellSize).floor();
    final y0 = (top / widget.gridCellSize).floor();
    final y1 = (bottom / widget.gridCellSize).floor();

    for (int y = y0; y <= y1; y++) {
      for (int x = x0; x <= x1; x++) {
        final idx = y * _cols + x;
        if (idx >= 0 && idx < _grid.length && _grid[idx] == 0) {
          _grid[idx] = 1;
          _scratched++;
        }
      }
    }

    final percent = _scratched / (_cols * _rows);
    if (!_isRevealing && percent >= widget.revealThreshold) {
      _startReveal();
    }
  }

  void _startReveal() {
    _isRevealing = true;
    _revealController.forward();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        _initGridIfNeeded(size);

        final coverOpacity = 1.0 - _revealController.value;

        return Stack(
          children: [
            Positioned.fill(child: widget.child),
            if (!_fullyRevealed)
              Positioned.fill(
                child: GestureDetector(
                  onPanDown: (d) => _addPoint(d.localPosition, size),
                  onPanUpdate: (d) => _addPoint(d.localPosition, size),
                  onPanEnd: (_) => _endStroke(),
                  child: CustomPaint(
                    painter: _ScratchPainter(
                      points: _points,
                      brushSize: widget.brushSize,
                      coverColor: widget.coverColor.withAlpha(
                        (coverOpacity * 255).clamp(0, 255).toInt(),
                      ),
                    ),
                    child: Container(),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ScratchPainter extends CustomPainter {
  final List<Offset> points;
  final double brushSize;
  final Color coverColor;

  _ScratchPainter({
    required this.points,
    required this.brushSize,
    required this.coverColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // Use a saveLayer so we can use blend modes to "erase" the top layer
    canvas.saveLayer(rect, Paint());

    // Draw the solid cover (may be partially transparent during reveal)
    final coverPaint = Paint()..color = coverColor;
    canvas.drawRect(rect, coverPaint);

    // Eraser paint that clears pixels
    final eraser = Paint()
      ..blendMode = BlendMode.clear
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    for (final p in points) {
      if (p == Offset.infinite) continue;
      canvas.drawCircle(p, brushSize / 2, eraser);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) {
    if (old is! _ScratchPainter) return true;
    final other = old;
    return other.points != points ||
        other.brushSize != brushSize ||
        other.coverColor != coverColor;
  }
}
