import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../models/match_models.dart';
import '../../services/sound_service.dart';

class DotConnectPuzzleWidget extends StatefulWidget {
  const DotConnectPuzzleWidget({
    required this.puzzles,
    required this.onPuzzleSolved,
    required this.enabled,
    super.key,
  });

  final List<String> puzzles;
  final void Function(int puzzleIndex, bool correct, List<List<int>> path) onPuzzleSolved;
  final bool enabled;

  @override
  State<DotConnectPuzzleWidget> createState() => _DotConnectPuzzleWidgetState();
}

class _DotConnectPuzzleWidgetState extends State<DotConnectPuzzleWidget> {
  int currentPuzzleIndex = 0;
  List<List<int>> currentPath = [];
  Set<String> pathCells = {};
  int solvedCount = 0;
  bool submitted = false;

  DotConnectPuzzle? get currentPuzzle {
    if (currentPuzzleIndex >= widget.puzzles.length) return null;
    try {
      final json = jsonDecode(widget.puzzles[currentPuzzleIndex]) as Map<String, dynamic>;
      return DotConnectPuzzle.fromJson(json);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final puzzle = currentPuzzle;
    if (puzzle == null || submitted) {
      return Center(
        child: Text(
          submitted ? 'SOLVED $solvedCount / ${widget.puzzles.length}' : 'Loading...',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w900,
          ),
        ),
      );
    }

    return Column(
      children: [
        _PuzzleHeader(
          puzzleIndex: currentPuzzleIndex,
          totalPuzzles: widget.puzzles.length,
          solvedCount: solvedCount,
        ),
        const Text(
          'Drag from 1. Tap the trail to rewind or an unused cell to reset.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white70, fontSize: 12),
        ),
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 1,
              child: _DotConnectGrid(
                puzzle: puzzle,
                currentPath: currentPath,
                pathCells: pathCells,
                onCellTap: widget.enabled ? _onCellTap : null,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _DotConnectControls(
          onReset: widget.enabled ? _resetPath : null,
          onUndo: widget.enabled && currentPath.isNotEmpty ? _undoLast : null,
        ),
      ],
    );
  }

  void _onCellTap(int row, int col, bool press) {
    if (submitted) return;

    final puzzle = currentPuzzle;
    if (puzzle == null || row < 0 || col < 0 ||
        row >= puzzle.rows || col >= puzzle.cols) return;
    final key = '$row,$col';
    bool here(List<int> cell) => cell[0] == row && cell[1] == col;
    if (press && currentPath.isNotEmpty) {
      final index = currentPath.indexWhere(here);
      if (index < 0) {
        _resetPath();
      } else if (index < currentPath.length - 1) {
        setState(() {
          currentPath.removeRange(index + 1, currentPath.length);
          pathCells = currentPath.map((cell) => '${cell[0]},${cell[1]}').toSet();
        });
      }
      return;
    }
    if (currentPath.isEmpty) {
      if (!press || !here(puzzle.dots.first)) return;
    } else {
      final last = currentPath.last;
      if ((last[0] - row).abs() + (last[1] - col).abs() != 1) return;
      if (pathCells.contains(key)) {
        if (currentPath.length > 1 && here(currentPath[currentPath.length - 2])) {
          _undoLast();
        }
        return;
      }
      bool previous(List<int> cell) => cell[0] == last[0] && cell[1] == last[1];
      for (final wall in puzzle.walls) {
        if ((here(wall.first) && previous(wall.last)) ||
            (here(wall.last) && previous(wall.first))) return;
      }
      final number = puzzle.dots.indexWhere(here);
      if (number >= 0) {
        final next = puzzle.dots.indexWhere(
          (dot) => !pathCells.contains('${dot[0]},${dot[1]}'),
        );
        if (number != next) return;
        if (number == puzzle.dots.length - 1 &&
            currentPath.length + 1 != puzzle.rows * puzzle.cols) return;
      }
    }

    setState(() {
      currentPath.add([row, col]);
      pathCells.add(key);
    });

    SoundService.instance.playMove();
    _checkIfSolved();
  }

  void _resetPath() {
    setState(() {
      currentPath = [];
      pathCells = {};
    });
  }

  void _undoLast() {
    if (currentPath.isEmpty) return;
    final last = currentPath.removeLast();
    pathCells.remove('${last[0]},${last[1]}');
    setState(() {});
  }

  void _checkIfSolved() {
    final puzzle = currentPuzzle;
    if (puzzle == null) return;

    if (currentPath.length == puzzle.rows * puzzle.cols) {
      solvedCount++;
      widget.onPuzzleSolved(currentPuzzleIndex, true, List<List<int>>.from(currentPath));

      SoundService.instance.playNotify();

      if (currentPuzzleIndex < widget.puzzles.length - 1) {
        setState(() {
          currentPuzzleIndex++;
          currentPath = [];
          pathCells = {};
        });
      } else {
        setState(() => submitted = true);
      }
    }
  }
}

class _PuzzleHeader extends StatelessWidget {
  const _PuzzleHeader({
    required this.puzzleIndex,
    required this.totalPuzzles,
    required this.solvedCount,
  });

  final int puzzleIndex;
  final int totalPuzzles;
  final int solvedCount;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          'PUZZLE ${puzzleIndex + 1} / $totalPuzzles',
          style: const TextStyle(
            color: Color(0xff94a3b8),
            fontWeight: FontWeight.w900,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(width: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xff121720),
            border: Border.all(color: const Color(0xff303844)),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            'SOLVED $solvedCount',
            style: const TextStyle(
              color: Color(0xff81fbb8),
              fontWeight: FontWeight.w900,
              fontSize: 12,
            ),
          ),
        ),
      ],
    );
  }
}

class _DotConnectGrid extends StatelessWidget {
  const _DotConnectGrid({
    required this.puzzle,
    required this.currentPath,
    required this.pathCells,
    required this.onCellTap,
  });

  final DotConnectPuzzle puzzle;
  final List<List<int>> currentPath;
  final Set<String> pathCells;
  final void Function(int row, int col, bool press)? onCellTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cellSize = min(
          constraints.maxWidth / puzzle.cols,
          constraints.maxHeight / puzzle.rows,
        );
        final totalWidth = cellSize * puzzle.cols;
        final totalHeight = cellSize * puzzle.rows;

        void trace(Offset offset, bool press) {
          if (cellSize <= 0) return;
          onCellTap?.call(
            (offset.dy / cellSize).floor(),
            (offset.dx / cellSize).floor(),
            press,
          );
        }

        return Center(
          child: SizedBox(
            width: totalWidth,
            height: totalHeight,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (event) => trace(event.localPosition, true),
              onPointerMove: (event) => trace(event.localPosition, false),
              child: CustomPaint(
                painter: _GridPainter(
                  puzzle: puzzle,
                  cellSize: cellSize,
                  currentPath: List.of(currentPath),
                  pathCells: pathCells,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GridPainter extends CustomPainter {
  _GridPainter({
    required this.puzzle,
    required this.cellSize,
    required this.currentPath,
    required this.pathCells,
  });

  final DotConnectPuzzle puzzle;
  final double cellSize;
  final List<List<int>> currentPath;
  final Set<String> pathCells;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = const Color(0xff485460)
      ..style = PaintingStyle.stroke;
    for (int r = 0; r < puzzle.rows; r++) {
      for (int c = 0; c < puzzle.cols; c++) {
        canvas.drawRect(
          Rect.fromLTWH(c * cellSize, r * cellSize, cellSize, cellSize), grid,
        );
      }
    }
    final barrier = Paint()
      ..color = const Color(0xffffc379)
      ..strokeWidth = cellSize * 0.095
      ..strokeCap = StrokeCap.round;
    for (final wall in puzzle.walls) {
      final a = wall.first;
      final b = wall.last;
      final start = Offset(max(a[1], b[1]) * cellSize, max(a[0], b[0]) * cellSize);
      final delta = a[0] == b[0] ? Offset(0, cellSize) : Offset(cellSize, 0);
      canvas.drawLine(start, start + delta, barrier);
    }
    _drawPath(canvas);
    _drawDots(canvas);
  }

  void _drawPath(Canvas canvas) {
    if (currentPath.length < 2) return;

    final paint = Paint()
      ..color = const Color(0xff4fcbff)
      ..strokeWidth = cellSize * 0.25
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final path = Path();
    final first = currentPath[0];
    path.moveTo(
      first[1] * cellSize + cellSize / 2,
      first[0] * cellSize + cellSize / 2,
    );

    for (int i = 1; i < currentPath.length; i++) {
      final cell = currentPath[i];
      path.lineTo(
        cell[1] * cellSize + cellSize / 2,
        cell[0] * cellSize + cellSize / 2,
      );
    }

    canvas.drawPath(path, paint);
  }

  void _drawDots(Canvas canvas) {
    final dotPaint = Paint()..style = PaintingStyle.fill;

    for (int i = 0; i < puzzle.dots.length; i++) {
      final dot = puzzle.dots[i];
      final cx = dot[1] * cellSize + cellSize / 2;
      final cy = dot[0] * cellSize + cellSize / 2;
      final radius = cellSize * 0.31;

      dotPaint.color = pathCells.contains('${dot[0]},${dot[1]}')
          ? const Color(0xff81fbb8)
          : const Color(0xfff3ede0);
      canvas.drawCircle(Offset(cx, cy), radius, dotPaint);
      final label = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: TextStyle(
            fontSize: cellSize * 0.36,
            fontWeight: FontWeight.w900,
            color: const Color(0xff192334),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, Offset(cx - label.width / 2, cy - label.height / 2));
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) {
    return oldDelegate.currentPath != currentPath ||
        oldDelegate.pathCells != pathCells;
  }
}

class _DotConnectControls extends StatelessWidget {
  const _DotConnectControls({
    required this.onReset,
    required this.onUndo,
  });

  final VoidCallback? onReset;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        OutlinedButton.icon(
          onPressed: onUndo,
          icon: const Icon(Icons.undo, size: 18),
          label: const Text('UNDO'),
          style: OutlinedButton.styleFrom(
            foregroundColor: onUndo != null ? Colors.white : const Color(0xff555555),
            side: const BorderSide(color: Color(0xff303844)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
        const SizedBox(width: 12),
        OutlinedButton.icon(
          onPressed: onReset,
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('RESET'),
          style: OutlinedButton.styleFrom(
            foregroundColor: onReset != null ? const Color(0xffff8a80) : const Color(0xff555555),
            side: const BorderSide(color: Color(0xff303844)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
      ],
    );
  }
}
