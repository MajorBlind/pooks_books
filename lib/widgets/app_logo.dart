import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../services/mac_window.dart';
import '../services/palette_setting.dart';
import '../theme.dart';

// The app's logo in the chosen color
class AppLogo extends StatelessWidget {
  final double size;

  const AppLogo({super.key, required this.size});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: PaletteSetting.logo.current,
    builder: (context, palette, _) => CustomPaint(
      size: Size.square(size),
      painter: LogoPainter(palette.colors),
    ),
  );
}

// The same drawing as assets/icon/app_icon.svg, which is 1024 wide
class LogoPainter extends CustomPainter {
  final AppColors colors;

  const LogoPainter(this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 1024);
    canvas.drawRRect(
      RRect.fromLTRBR(100, 100, 924, 924, const Radius.circular(186)),
      Paint()..color = colors.bright,
    );

    canvas.translate(-48, -6);
    final bookmark = Path()
      ..moveTo(356, 288)
      ..arcToPoint(const Offset(404, 240), radius: const Radius.circular(48))
      ..lineTo(568, 240)
      ..arcToPoint(const Offset(568, 632), radius: const Radius.circular(196))
      ..lineTo(500, 632)
      ..lineTo(500, 806)
      ..lineTo(428, 744)
      ..lineTo(356, 806)
      ..close();
    canvas.drawPath(bookmark, Paint()..color = AppColors.cream);

    canvas.translate(369.49, 247.29);
    canvas.scale(0.3643);
    final heart = Path()
      ..moveTo(512, 790)
      ..cubicTo(420, 700, 232, 590, 232, 430)
      ..cubicTo(232, 330, 305, 268, 385, 268)
      ..cubicTo(445, 268, 490, 300, 512, 345)
      ..cubicTo(534, 300, 579, 268, 639, 268)
      ..cubicTo(719, 268, 792, 330, 792, 430)
      ..cubicTo(792, 590, 604, 700, 512, 790)
      ..close();
    canvas.drawPath(heart, Paint()..color = colors.accent);
    canvas.restore();
  }

  @override
  bool shouldRepaint(LogoPainter old) => old.colors != colors;
}

Future<Uint8List> drawLogoPng(AppPalette palette, {int size = 512}) async {
  final recorder = ui.PictureRecorder();
  LogoPainter(palette.colors)
      .paint(Canvas(recorder), Size.square(size.toDouble()));
  final picture = recorder.endRecording();
  final image = await picture.toImage(size, size);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}

// Keeps the Mac's Dock icon the same color as the logo while the app is open
void matchDockIconToLogo() {
  final logo = PaletteSetting.logo.current;
  Future<void> update() async {
    final palette = logo.value;
    try {
      final png = palette == AppPalette.rose ? null : await drawLogoPng(palette);
      // Another color may have been chosen while this one was being drawn
      if (palette == logo.value) await MacWindow.setDockIcon(png);
    } catch (e) {
      debugPrint('Could not change the Dock icon: $e');
    }
  }

  logo.addListener(update);
  if (logo.value != AppPalette.rose) update();
}
