import 'dart:math';

import 'package:material_ui/material_ui.dart';

const serif = 'DiarySerif';
const ink = Color(0xFF1E2540);
const muted = Color(0xFF6B728A);
const body2 = Color(0xFF5A617A);
const hairline = Color(0xFFE8EAF1);
const danger = Color(0xFFB93040);

class Scheme {
  const Scheme(this.id, this.name, this.sky, this.far, this.near, this.accent, this.deep, this.wash);
  final String id, name;
  final List<Color> sky;
  final Color far, near;
  final Color accent, deep, wash;

  static Scheme of(String id) => schemes.firstWhere((s) => s.id == id, orElse: () => schemes.first);
}

const schemes = [
  Scheme('night', '夜山', [Color(0xFF0B1338), Color(0xFF26397F), Color(0xFF8FA3E6)],
      Color(0xFF6A80D0), Color(0xFF0B1334), Color(0xFF2F4BC7), Color(0xFF17255F), Color(0xFFAAB8EE)),
  Scheme('dusk', '晚霞', [Color(0xFF2A1A4E), Color(0xFF8C4377), Color(0xFFF6B08F)],
      Color(0xFFBE6886), Color(0xFF26133A), Color(0xFFA23E6C), Color(0xFF4A2258), Color(0xFFE3B3C8)),
  Scheme('mist', '晨雾', [Color(0xFF17424D), Color(0xFF3B777C), Color(0xFF8DBDB6)],
      Color(0xFF548C8A), Color(0xFF0E3037), Color(0xFF23737A), Color(0xFF17474F), Color(0xFFA5CFCD)),
  Scheme('snow', '初雪', [Color(0xFF242A38), Color(0xFF63708A), Color(0xFFD5DDEA)],
      Color(0xFF929FB8), Color(0xFF1B202C), Color(0xFF4C5D7E), Color(0xFF2A3142), Color(0xFFB9C3D6)),
];

ThemeData themeFor(Scheme s) => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: s.accent, primary: s.accent, surface: Colors.white, error: danger),
      scaffoldBackgroundColor: Colors.white,
      textTheme: const TextTheme().apply(bodyColor: ink, displayColor: ink),
      textSelectionTheme: TextSelectionThemeData(
          cursorColor: s.accent, selectionColor: s.wash.withValues(alpha: .5), selectionHandleColor: s.accent),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: ink),
    );

/// 山景：同一套山形，四种配色。
class Scenery extends StatelessWidget {
  const Scenery(this.scheme, {super.key, required this.ridge, required this.moon, this.moonSize = 14});
  final Scheme scheme;
  final double ridge; // 山的高度
  final Alignment moon;
  final double moonSize;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
      child: CustomPaint(painter: _SceneryPainter(scheme, ridge, moon, moonSize), size: Size.infinite));
}

class _SceneryPainter extends CustomPainter {
  _SceneryPainter(this.s, this.ridge, this.moon, this.moonSize);
  final Scheme s;
  final double ridge, moonSize;
  final Alignment moon;

  static double _rnd(num i, num q) {
    final v = sin(i * 127.1 + q * 311.7) * 43758.5453;
    return v - v.floorToDouble();
  }

  static double _noise(double x, num q) {
    final i = x.floorToDouble(), f = x - i, u = f * f * (3 - 2 * f);
    return _rnd(i, q) * (1 - u) + _rnd(i + 1, q) * u;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, all = Offset.zero & size;
    canvas.clipRect(all);
    canvas.drawRect(
        all,
        Paint()
          ..shader = LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: s.sky, stops: [0, .5, max(.55, 1 - ridge / h * .45)]).createShader(all));
    for (var k = 0; k < 26; k++) {
      canvas.drawCircle(Offset(_rnd(k, 3) * w, _rnd(k, 8) * (h - ridge) * .62), .5 + _rnd(k, 5) * .7,
          Paint()..color = Colors.white.withValues(alpha: .25 + _rnd(k, 6) * .5));
    }
    final c = moon.alongSize(size), glow = Rect.fromCircle(center: c, radius: moonSize * 4.6);
    canvas.drawCircle(
        c, moonSize * 4.6,
        Paint()
          ..shader = RadialGradient(
              colors: [Colors.white.withValues(alpha: .42), Colors.white.withValues(alpha: 0)],
              stops: const [.18, 1]).createShader(glow));
    canvas.drawCircle(c, moonSize, Paint()..color = const Color(0xFFFDFDFF));

    const freq = [.011, .013, .0125, .015, .012];
    final haze = Color.lerp(s.far, Colors.white, .15)!;
    for (var k = 0; k < 5; k++) {
      final path = Path()..moveTo(0, h);
      for (var x = 0.0; x <= w + 2; x += 2) {
        final n = _noise(x * freq[k] + k * 7, k + 2) * .72 +
            _noise(x * freq[k] * 2.7, k + 11) * .2 +
            _noise(x * freq[k] * 8, k + 21) * .06;
        path.lineTo(x, h - ridge * (.62 - k * .13) - ridge * .5 * (n - .2));
      }
      path
        ..lineTo(w + 2, h)
        ..close();
      final top = Color.lerp(s.far, s.near, k / 4)!;
      canvas.drawPath(
          path,
          Paint()
            ..shader = LinearGradient(
                begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [top, k == 4 ? top : Color.lerp(top, haze, .55)!]).createShader(path.getBounds()));
    }
  }

  @override
  bool shouldRepaint(_SceneryPainter o) => o.s != s || o.ridge != ridge || o.moon != moon;
}
