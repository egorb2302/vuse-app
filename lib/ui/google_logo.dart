import 'package:flutter/material.dart';

const googleLogoViewBox = 48.0;

const _googleBlue = Color(0xFF4285F4);
const _googleGreen = Color(0xFF34A853);
const _googleYellow = Color(0xFFFBBC05);
const _googleRed = Color(0xFFEA4335);

const googleLogoShapes = <(Color, String)>[
  (
    _googleRed,
    'M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 '
        '14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z',
  ),
  (
    _googleBlue,
    'M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 '
        '5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z',
  ),
  (
    _googleYellow,
    'M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19'
        'C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z',
  ),
  (
    _googleGreen,
    'M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 '
        '2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z',
  ),
];

final _tokens = RegExp(r'[a-zA-Z]|-?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?');

Path parseSvgPath(String data) {
  final tokens = _tokens.allMatches(data).map((m) => m[0]!).toList();
  final path = Path();
  var i = 0;
  var command = '';
  var x = 0.0, y = 0.0;
  var startX = 0.0, startY = 0.0;
  var lastX2 = 0.0, lastY2 = 0.0;
  var lastWasCubic = false;
  double next() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    if (RegExp(r'[a-zA-Z]').hasMatch(tokens[i])) command = tokens[i++];
    final relative = command == command.toLowerCase();
    final dx = relative ? x : 0.0;
    final dy = relative ? y : 0.0;
    var cubic = false;
    switch (command.toLowerCase()) {
      case 'm':
        x = dx + next();
        y = dy + next();
        startX = x;
        startY = y;
        path.moveTo(x, y);
        command = relative ? 'l' : 'L';
      case 'l':
        x = dx + next();
        y = dy + next();
        path.lineTo(x, y);
      case 'h':
        x = dx + next();
        path.lineTo(x, y);
      case 'v':
        y = dy + next();
        path.lineTo(x, y);
      case 'c':
        final x1 = dx + next(), y1 = dy + next();
        final x2 = dx + next(), y2 = dy + next();
        x = dx + next();
        y = dy + next();
        path.cubicTo(x1, y1, x2, y2, x, y);
        lastX2 = x2;
        lastY2 = y2;
        cubic = true;
      case 's':
        final x1 = lastWasCubic ? 2 * x - lastX2 : x;
        final y1 = lastWasCubic ? 2 * y - lastY2 : y;
        final x2 = dx + next(), y2 = dy + next();
        x = dx + next();
        y = dy + next();
        path.cubicTo(x1, y1, x2, y2, x, y);
        lastX2 = x2;
        lastY2 = y2;
        cubic = true;
      case 'z':
        path.close();
        x = startX;
        y = startY;
      default:
        throw FormatException('Unsupported path command $command');
    }
    lastWasCubic = cubic;
  }
  return path;
}

final _googleLogoPaths = [
  for (final (color, data) in googleLogoShapes) (color, parseSvgPath(data)),
];

class GoogleLogo extends StatelessWidget {
  const GoogleLogo({super.key, this.size = 24});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: const _GoogleLogoPainter()),
    ),
  );
}

class _GoogleLogoPainter extends CustomPainter {
  const _GoogleLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(
      size.width / googleLogoViewBox,
      size.height / googleLogoViewBox,
    );
    for (final (color, path) in _googleLogoPaths) {
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
