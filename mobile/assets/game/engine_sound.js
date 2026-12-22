// Motor sintetizado con WebAudio: no hay archivos de audio que cargar.
// Se fabrica un ciclo de combustión (6 explosiones por cada 2 vueltas del
// cigüeñal, un poco desparejas como en un motor real) y se reproduce en bucle más
// rápido o más lento según las rpm. Las resonancias del escape van después del
// bucle, así que no cambian con el tono, como pasa en un coche de verdad.
// Las rpm salen de la velocidad con 8 marchas simuladas. Solo suena el jugador.

// m/s al tope de cada marcha; la última pasa un poco de v_max (80 m/s en los JSON)
const GEAR_TOP = [18, 28, 38, 47, 56, 64, 72, 84];
const IDLE_RPM = 4000;
const MAX_RPM = 12000;
const CYLINDERS = 6; // V6 de cuatro tiempos: 3 explosiones por vuelta
const DOWNSHIFT_MARGIN = 0.92; // histéresis: sin ella, a velocidad de frontera la marcha tiembla
const ON_THROTTLE = 0.5; // m/s² de aceleración: por encima, el motor va "con carga"
const OFF_THROTTLE = -0.5;
const VOLUME = 0.14; // de fondo: con más, a los pocos minutos aturde
const BASE_RPM = 6000; // rpm a las que se fabrica el ciclo: playbackRate = rpm / BASE_RPM
const CYCLES = 24; // ciclos distintos en el bucle, para que no se oiga la repetición
const CYLINDER_GAIN = [1, 0.8, 0.93, 0.76, 0.97, 0.85]; // cilindros desparejos: el "gruñido"
const POP_RPM = 7000; // al soltar el gas por encima de estas rpm, el escape petardea
const POPS_PER_SECOND = 7;

/** Marcha (1–8) y rpm para una velocidad, partiendo de la marcha actual. */
export function gearbox(speed, gear = 1) {
  let g = Math.min(Math.max(gear, 1), GEAR_TOP.length);
  while (g < GEAR_TOP.length && speed > GEAR_TOP[g - 1]) g++;
  while (g > 1 && speed < GEAR_TOP[g - 2] * DOWNSHIFT_MARGIN) g--;
  const rpm = Math.min(MAX_RPM, Math.max(IDLE_RPM, (MAX_RPM * speed) / GEAR_TOP[g - 1]));
  return { gear: g, rpm };
}

/** Explosiones por segundo, la nota que se oye. */
export const firingHz = (rpm) => (rpm / 120) * CYLINDERS;

export function createEngineSound(ctx) {
  const out = ctx.createGain();
  out.gain.value = 0;
  out.connect(ctx.destination);

  const engine = ctx.createBufferSource();
  engine.buffer = combustionLoop(ctx);
  engine.loop = true;
  const grit = ctx.createWaveShaper();
  grit.curve = saturation(2.2);
  grit.oversample = '2x';
  const tone = ctx.createBiquadFilter();
  tone.type = 'lowpass';
  tone.Q.value = 0.7;
  const chain = [
    grit,
    filter(ctx, 'highpass', 45, 0.7), // sin continua ni retumbe sordo
    filter(ctx, 'peaking', 170, 1.1, 7), // el tubo de escape
    filter(ctx, 'peaking', 820, 1.4, 5), // el chasis y la caja de aire
    tone,
    out,
  ];
  chain.reduce((from, to) => from.connect(to), engine);
  engine.start();

  const noise = noiseBuffer(ctx, 0.6);
  const state = { gear: 1, rpm: IDLE_RPM, load: 0 };
  let lastUpdate = ctx.currentTime;

  /** Ruido que se apaga solo: un golpe (choque) o un petardeo del escape. */
  function burst(gainValue, lowpassHz, seconds) {
    const src = ctx.createBufferSource();
    src.buffer = noise;
    const gain = ctx.createGain();
    gain.gain.value = gainValue;
    src.connect(filter(ctx, 'lowpass', lowpassHz, 0.9)).connect(gain).connect(ctx.destination);
    src.start(ctx.currentTime, Math.random() * 0.1, seconds);
  }

  return {
    state,
    /** speed en m/s, accel en m/s²; audible = falso en pausa, al terminar o fuera de carrera. */
    update(speed, accel, audible) {
      Object.assign(state, gearbox(speed, state.gear));
      if (accel > ON_THROTTLE) state.load = 1;
      else if (accel < OFF_THROTTLE) state.load = 0;
      const t = ctx.currentTime;
      const dt = Math.min(0.1, t - lastUpdate);
      lastUpdate = t;
      engine.playbackRate.setTargetAtTime(state.rpm / BASE_RPM, t, 0.03);
      // con gas suena más abierto y fuerte; sin gas, ahogado; al ralentí, casi de fondo
      tone.frequency.setTargetAtTime(700 + state.load * 2000 + state.rpm * 0.1, t, 0.06);
      const revs = (state.rpm - IDLE_RPM) / (MAX_RPM - IDLE_RPM);
      const level = VOLUME * (0.35 + 0.65 * state.load) * (0.6 + 0.4 * revs);
      out.gain.setTargetAtTime(audible ? level : 0, t, 0.06);
      const overrun = audible && state.load === 0 && state.rpm > POP_RPM;
      if (overrun && Math.random() < POPS_PER_SECOND * dt) burst(0.03 + Math.random() * 0.03, 1500, 0.04);
    },
    /** Golpe de un choque; strength de 0 a 1 (impulso y distancia al jugador). */
    crash(strength) {
      burst(Math.min(1, strength) * 0.45, 400 + 1600 * strength, 0.6);
    },
  };
}

function filter(ctx, type, frequency, q, gainDb = 0) {
  const f = ctx.createBiquadFilter();
  f.type = type;
  f.frequency.value = frequency;
  f.Q.value = q;
  f.gain.value = gainDb;
  return f;
}

/**
 * CYCLES ciclos de combustión a BASE_RPM. Cada explosión es un pulso de presión
 * con aspereza, de fuerza un poco distinta en cada cilindro y en cada ciclo.
 * La cola de la última explosión se envuelve al inicio: el bucle no hace clic.
 */
function combustionLoop(ctx) {
  const sr = ctx.sampleRate;
  const firing = 120 / BASE_RPM / CYLINDERS; // s entre explosiones
  const length = Math.round(sr * firing * CYLINDERS * CYCLES);
  const buffer = ctx.createBuffer(1, length, sr);
  const d = buffer.getChannelData(0);
  const attack = firing * 0.04;
  const decay = firing * 0.3;
  const tail = Math.round(firing * 1.6 * sr);
  for (let n = 0; n < CYLINDERS * CYCLES; n++) {
    const jitter = (Math.random() - 0.5) * firing * 0.05;
    const amp = CYLINDER_GAIN[n % CYLINDERS] * (0.85 + Math.random() * 0.3);
    const i0 = Math.round((n * firing + jitter) * sr);
    for (let i = 0; i < tail; i++) {
      const t = i / sr;
      const pulse = (1 - Math.exp(-t / attack)) * Math.exp(-t / decay);
      const rebound = 0.35 * Math.exp(-t / (decay * 2.5)); // la presión rebota bajo cero
      d[(((i0 + i) % length) + length) % length] += amp * (pulse * (0.75 + 0.5 * Math.random()) - rebound);
    }
  }
  let mean = 0;
  for (let i = 0; i < length; i++) mean += d[i] / length;
  let peak = 0;
  for (let i = 0; i < length; i++) peak = Math.max(peak, Math.abs((d[i] -= mean)));
  for (let i = 0; i < length; i++) d[i] /= peak;
  return buffer;
}

/** Saturación suave (tanh): redondea los picos y añade armónicos, como un escape a tope. */
function saturation(drive) {
  const curve = new Float32Array(1024);
  for (let i = 0; i < curve.length; i++) {
    const x = (i / (curve.length - 1)) * 2 - 1;
    curve[i] = Math.tanh(drive * x) / Math.tanh(drive);
  }
  return curve;
}

/** Ruido blanco que se apaga solo. */
function noiseBuffer(ctx, seconds) {
  const length = Math.round(ctx.sampleRate * seconds);
  const buffer = ctx.createBuffer(1, length, ctx.sampleRate);
  const data = buffer.getChannelData(0);
  for (let i = 0; i < length; i++) data[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / length, 3);
  return buffer;
}
