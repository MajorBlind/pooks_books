import 'package:material_ui/material_ui.dart';

import '../theme.dart';

// A shelf waiting for books: a plant, a bookend and one leaning book
class EmptyShelf extends StatelessWidget {
  final double width;

  const EmptyShelf({super.key, this.width = 420});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(width, width * 0.5),
      painter: _ShelfPainter(context.colors),
    ),
  );
}

// Drawn 400 wide and 200 high, then scaled
class _ShelfPainter extends CustomPainter {
  final AppColors colors;

  const _ShelfPainter(this.colors);

  static const _shelfTop = 180.0;
  static const _leaf = Color(0xFF7FA071);
  static const _darkLeaf = Color(0xFF5E8053);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 400);
    _paintPlant(canvas);
    _paintBookend(canvas);
    _paintBook(canvas);
    canvas.drawRRect(
      RRect.fromLTRBR(0, _shelfTop, 400, 194, const Radius.circular(7)),
      Paint()..color = colors.bright,
    );
    canvas.restore();
  }

  void _paintPlant(Canvas canvas) {
    void leaf(double angle, double length, Color color) {
      canvas.save();
      canvas.translate(86, 132);
      canvas.rotate(angle);
      canvas.drawPath(
        Path()
          ..quadraticBezierTo(-length * 0.32, -length * 0.55, 0, -length)
          ..quadraticBezierTo(length * 0.32, -length * 0.55, 0, 0),
        Paint()..color = color,
      );
      canvas.restore();
    }

    leaf(-0.95, 66, _darkLeaf);
    leaf(0.95, 66, _darkLeaf);
    leaf(-0.45, 86, _leaf);
    leaf(0.5, 82, _leaf);
    leaf(0, 100, _darkLeaf);

    final pot = Paint()..color = colors.accent;
    canvas.drawPath(
      Path()
        ..moveTo(60, 138)
        ..lineTo(112, 138)
        ..lineTo(105, _shelfTop)
        ..lineTo(67, _shelfTop)
        ..close(),
      pot,
    );
    canvas.drawRRect(
      RRect.fromLTRBR(55, 128, 117, 142, const Radius.circular(4)),
      pot,
    );
  }

  void _paintBookend(Canvas canvas) {
    final metal = Paint()..color = colors.muted;
    canvas.drawRRect(
      RRect.fromLTRBAndCorners(
        322, 104, 332, _shelfTop,
        topLeft: const Radius.circular(5),
        topRight: const Radius.circular(5),
      ),
      metal,
    );
    canvas.drawRect(const Rect.fromLTRB(322, 173, 366, _shelfTop), metal);
  }

  // Stands on its lower right corner and rests on the top of the bookend
  void _paintBook(Canvas canvas) {
    canvas.save();
    canvas.translate(298.5, _shelfTop);
    canvas.rotate(0.3);
    canvas.drawRRect(
      RRect.fromLTRBR(-30, -122, 0, 0, const Radius.circular(4)),
      Paint()..color = colors.bright,
    );
    final band = Paint()..color = colors.accent;
    canvas.drawRect(const Rect.fromLTRB(-30, -108, 0, -103), band);
    canvas.drawRect(const Rect.fromLTRB(-30, -19, 0, -14), band);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShelfPainter old) => old.colors != colors;
}
