// Daño por choques. Es una regla del juego (cuánto castiga un golpe), así que
// vive en el dominio: la física solo mide el impulso del contacto.

import 'dart:math';

/// Impulso (kg·m/s) por debajo del cual un roce no hace daño: ~5 m/s (18 km/h)
/// de golpe con un coche de 800 kg.
const damageThreshold = 4000.0;

/// Impulso por encima del umbral que destroza el motor de un solo golpe lateral.
const retireImpulse = 60000.0;

/// Con el alerón delantero roto se pierde carga aerodinámica: ~25 % de agarre.
const minGripFactor = 0.75;

/// Con el motor tocado se pierde hasta un 40 % de potencia.
const minPowerFactor = 0.6;

/// A partir de aquí el alerón se cae del coche (el render lo esconde).
const wingBreakLevel = 0.6;

const _frontalWingHit = 2.0, _frontalEngineHit = 0.5;
const _sideWingHit = 0.4, _sideEngineHit = 1.0;

class DamageState {
  const DamageState({this.frontWing = 0, this.engine = 0});

  static const none = DamageState();

  /// 0 = intacto, 1 = destrozado.
  final double frontWing;
  final double engine;

  /// Un golpe de frente se lo come sobre todo el alerón; uno lateral o trasero, la mecánica.
  DamageState applyImpact(double impulse, {required bool frontal}) {
    final excess = impulse - damageThreshold;
    if (excess <= 0) return this;
    final hit = excess / retireImpulse;
    return DamageState(
      frontWing: min(
        1,
        frontWing + hit * (frontal ? _frontalWingHit : _sideWingHit),
      ),
      engine: min(
        1,
        engine + hit * (frontal ? _frontalEngineHit : _sideEngineHit),
      ),
    );
  }

  bool get wingBroken => frontWing >= wingBreakLevel;
  bool get retired => engine >= 1;
  double get gripFactor => 1 - (1 - minGripFactor) * frontWing;
  double get powerFactor => 1 - (1 - minPowerFactor) * engine;

  @override
  bool operator ==(Object other) =>
      other is DamageState &&
      other.frontWing == frontWing &&
      other.engine == engine;

  @override
  int get hashCode => Object.hash(frontWing, engine);
}
