import 'dart:math';

import 'package:flutter/material.dart';

import '../models/book.dart';

// The colours, picture and size a book always has on the shelf. They come from
// its title and author, so they're the same on every device.
class BookLook {
  final Color background;
  final Color text;
  final Color shapes;
  final Color accent;
  final int picture;
  final double thickness;
  final double height;

  double get coverWidth => height * 2 / 3;

  BookLook._(
    (Color, Color, Color, Color) colors,
    this.picture,
    this.thickness,
    this.height,
  ) : background = colors.$1,
      text = colors.$2,
      shapes = colors.$3,
      accent = colors.$4;

  static const _palettes = [
    (Color(0xFFA9B79E), Color(0xFF2F3B29), Color(0xFFFFF8EE), Color(0xFF5E7152)),
    (Color(0xFF7E2640), Color(0xFFFFF8EE), Color(0xFFF48FB1), Color(0xFFD9A86C)),
    (Color(0xFFD9A86C), Color(0xFF3A1F29), Color(0xFFFFF8EE), Color(0xFF8E2F48)),
    (Color(0xFF33405C), Color(0xFFFFF8EE), Color(0xFFF4E6D3), Color(0xFFD9A86C)),
    (Color(0xFFD7CBE0), Color(0xFF3A2A4A), Color(0xFF7F6A97), Color(0xFF4C3A63)),
    (Color(0xFFF4B6A2), Color(0xFF4A1F1A), Color(0xFFFFF8EE), Color(0xFF5E7152)),
    (Color(0xFF4F6B66), Color(0xFFFFF8EE), Color(0xFFC6D8C4), Color(0xFF27403C)),
    (Color(0xFFF4E6D3), Color(0xFF3A1F29), Color(0xFF5E7152), Color(0xFFB43F5B)),
    (Color(0xFF9DBFCB), Color(0xFF1E3640), Color(0xFFFFF8EE), Color(0xFF33667A)),
  ];

  factory BookLook.of(Book book) {
    var hash = 7;
    for (final unit in '${book.title}|${book.author}'.toLowerCase().codeUnits) {
      hash = (hash * 31 + unit) % 1000003;
    }
    return BookLook._(
      _palettes[hash % _palettes.length],
      hash ~/ 9 % 4,
      40.0 + hash ~/ 36 % 4 * 4,
      180.0 + hash ~/ 144 % 4 * 9,
    );
  }
}

// A book's cover, or a drawn one when it has none or it can't be loaded
class BookCover extends StatelessWidget {
  final Book book;
  final double? width;
  // Only for the form, which keeps the colours steady while a title is typed
  final BookLook? look;

  const BookCover(this.book, {super.key, this.width, this.look});

  @override
  Widget build(BuildContext context) {
    final cover = DecoratedBox(
      decoration: const BoxDecoration(
        borderRadius: _corners,
        boxShadow: [
          BoxShadow(color: Color(0x385A1E32), blurRadius: 14, offset: Offset(0, 6)),
        ],
      ),
      child: ClipRRect(
        borderRadius: _corners,
        child: Stack(
          fit: StackFit.expand,
          children: [
            FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(width: 200, height: 300, child: _drawn()),
            ),
            if (book.coverPath != null)
              Image.network(
                book.coverPath!,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                errorBuilder: (context, error, stackTrace) =>
                    const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
    if (width == null) return cover;
    return SizedBox(width: width, height: width! * 1.5, child: cover);
  }

  static const _corners = BorderRadius.horizontal(
    left: Radius.circular(3),
    right: Radius.circular(8),
  );

  Widget _drawn() {
    final look = this.look ?? BookLook.of(book);
    return Material(
      color: look.background,
      child: CustomPaint(
        painter: _CoverPainter(look),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 18, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                book.title,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontFamily: 'Fredoka',
                  fontWeight: FontWeight.w600,
                  fontSize: 25,
                  height: 1.1,
                  color: look.text,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                book.author,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: TextScaler.noScaling,
                style: TextStyle(fontFamily: 'Nunito', fontSize: 15, color: look.text),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CoverPainter extends CustomPainter {
  final BookLook look;

  _CoverPainter(this.look);

  @override
  void paint(Canvas canvas, Size size) {
    final shapes = Paint()..color = look.shapes;
    final accent = Paint()..color = look.accent;
    final w = size.width;
    final h = size.height;

    Path hill(double left, double peak, double right) => Path()
      ..moveTo(0, h)
      ..lineTo(0, left)
      ..quadraticBezierTo(w * 0.4, peak, w, right)
      ..lineTo(w, h)
      ..close();

    switch (look.picture) {
      case 0: // Sun over a hill
        canvas.drawCircle(Offset(w / 2, h * 0.66), 46, shapes);
        canvas.drawPath(hill(h * 0.86, h * 0.72, h * 0.88), accent);
      case 1: // Moon and stars
        final moon = Path()
          ..addOval(Rect.fromCircle(center: Offset(w * 0.48, h * 0.72), radius: 52));
        final bite = Path()
          ..addOval(Rect.fromCircle(center: Offset(w * 0.66, h * 0.66), radius: 44));
        canvas.drawPath(Path.combine(PathOperation.difference, moon, bite), shapes);
        canvas.drawCircle(Offset(w * 0.78, h * 0.62), 7, accent);
        canvas.drawCircle(Offset(w * 0.24, h * 0.52), 5, accent);
      case 2: // Flower
        final center = Offset(w / 2, h * 0.66);
        canvas.drawRect(Rect.fromLTRB(w / 2 - 4, h * 0.7, w / 2 + 4, h), accent);
        for (var i = 0; i < 5; i++) {
          final angle = i * 2 * pi / 5 - pi / 2;
          canvas.drawCircle(center + Offset(cos(angle), sin(angle)) * 28, 22, shapes);
        }
        canvas.drawCircle(center, 15, accent);
      default: // Two hills
        canvas.drawPath(hill(h * 0.74, h * 0.5, h * 0.7), shapes);
        canvas.drawPath(hill(h * 0.9, h * 0.72, h * 0.84), accent);
    }

    // The fold next to the spine
    canvas.drawRect(Rect.fromLTWH(0, 0, 9, h), Paint()..color = const Color(0x24000000));
  }

  @override
  bool shouldRepaint(_CoverPainter old) =>
      old.look.background != look.background || old.look.picture != look.picture;
}
