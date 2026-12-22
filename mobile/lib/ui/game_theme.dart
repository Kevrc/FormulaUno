// Identidad del juego en un solo sitio: asfalto oscuro, rojo de carreras,
// letra cursiva gruesa y los colores de cronometraje de la F1 (morado = el más
// rápido, verde = válido, amarillo = pendiente). La usan el menú y la carrera.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const asphalt = Color(0xFF0B0D12);
const panel = Color(0xFF151922);
const panelHigh = Color(0xFF1E2430);
const racingRed = Color(0xFFE10600);
const kerbWhite = Color(0xFFF2F2F2);
const timingPurple = Color(0xFFB45CFF);
const timingGreen = Color(0xFF2BD96B);
const timingYellow = Color(0xFFFFC21A);

/// El menú va en vertical; la carrera gira a horizontal y al salir vuelve aquí.
const menuOrientations = [DeviceOrientation.portraitUp];

const teamColors = <String, Color>{
  'Escudería Cóndor': Color(0xFFD7263D),
  'Volta Racing': Color(0xFF1B4DD8),
  'Tormenta GP': Color(0xFFF4B400),
  'Ámbar Motorsport': Color(0xFFFF7A00),
  'Pacífico Racing': Color(0xFF00A19A),
  'Quasar F1 Team': Color(0xFF7B2FF7),
};

/// Rótulo de carreras: mayúsculas en cursiva gruesa.
const raceTitle = TextStyle(
  fontWeight: FontWeight.w900,
  fontStyle: FontStyle.italic,
  letterSpacing: 0.5,
);

/// Cifras de cronómetro que no bailan al cambiar.
const timing = TextStyle(
  fontWeight: FontWeight.w700,
  fontFeatures: [FontFeature.tabularFigures()],
);

const _bevel = BeveledRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(10)),
);

ThemeData gameTheme() {
  const scheme = ColorScheme.dark(
    primary: racingRed,
    onPrimary: Colors.white,
    secondary: kerbWhite,
    onSecondary: asphalt,
    tertiary: timingYellow,
    onTertiary: asphalt,
    error: Color(0xFFFF5A4F),
    surface: panel,
    onSurface: Colors.white,
    onSurfaceVariant: Colors.white70,
    surfaceContainerLowest: asphalt,
    surfaceContainerLow: panel,
    surfaceContainer: panel,
    surfaceContainerHigh: panelHigh,
    surfaceContainerHighest: panelHigh,
    outline: Colors.white24,
    outlineVariant: Colors.white12,
  );
  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: asphalt,
    textTheme: base.textTheme.copyWith(
      headlineSmall: base.textTheme.headlineSmall?.merge(raceTitle),
      titleLarge: base.textTheme.titleLarge?.merge(raceTitle),
      titleMedium: base.textTheme.titleMedium?.merge(raceTitle),
    ),
    cardTheme: const CardThemeData(
      color: panel,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(6)),
        side: BorderSide(color: Colors.white10),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: racingRed,
        foregroundColor: Colors.white,
        shape: _bevel,
        textStyle: raceTitle.copyWith(fontSize: 16),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: kerbWhite,
        side: const BorderSide(color: Colors.white38),
        shape: _bevel,
        textStyle: raceTitle.copyWith(fontSize: 14),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: kerbWhite),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: panel,
      border: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
      enabledBorder: OutlineInputBorder(
        borderSide: BorderSide(color: Colors.white24),
      ),
      focusedBorder: OutlineInputBorder(
        borderSide: BorderSide(color: racingRed, width: 2),
      ),
      labelStyle: TextStyle(color: Colors.white70),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: racingRed),
    dividerTheme: const DividerThemeData(color: Colors.white12),
    listTileTheme: const ListTileThemeData(
      selectedColor: kerbWhite,
      selectedTileColor: Color(0x33E10600),
    ),
  );
}

/// Franja de piano rojo y blanco, como el borde de una curva.
class KerbStripe extends StatelessWidget {
  const KerbStripe({super.key, this.height = 6});

  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    width: double.infinity,
    child: const CustomPaint(painter: _KerbPainter()),
  );
}

class _KerbPainter extends CustomPainter {
  const _KerbPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.height * 3;
    final paint = Paint();
    for (var i = 0; i * w < size.width + w; i++) {
      paint.color = i.isEven ? racingRed : kerbWhite;
      final x = i * w;
      canvas.drawPath(
        Path()
          ..moveTo(x, size.height)
          ..lineTo(x + w, size.height)
          ..lineTo(x + w + size.height, 0)
          ..lineTo(x + size.height, 0)
          ..close(),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_KerbPainter old) => false;
}

/// Fila de la torre de tiempos: franja con el color del equipo a la izquierda.
class TimingRow extends StatelessWidget {
  const TimingRow({
    super.key,
    required this.lead,
    required this.title,
    required this.subtitle,
    required this.time,
    required this.note,
    this.stripe = Colors.white24,
    this.timeColor = Colors.white,
    this.noteColor = Colors.white54,
    this.highlight = false,
  });

  final String lead;
  final String title;
  final String subtitle;
  final String time;
  final String note;
  final Color stripe;
  final Color timeColor;
  final Color noteColor;

  /// La fila del jugador, teñida de rojo.
  final bool highlight;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 4),
    padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
    decoration: BoxDecoration(
      color: highlight ? const Color(0x40E10600) : panel,
      border: Border(left: BorderSide(color: stripe, width: 4)),
    ),
    child: Row(
      children: [
        SizedBox(
          width: 40,
          child: Text(lead, style: raceTitle.copyWith(fontSize: 17)),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(
                subtitle,
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(time, style: timing.copyWith(fontSize: 16, color: timeColor)),
            Text(
              note.toUpperCase(),
              style: TextStyle(
                color: noteColor,
                fontSize: 11,
                letterSpacing: 0.8,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
