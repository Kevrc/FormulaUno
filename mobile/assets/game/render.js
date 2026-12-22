// Dibuja la carrera. Aquí no hay física: Dart (lib/logic) simula y manda poses
// ~30 veces por segundo con F1.frame(); este archivo interpola entre las dos
// últimas y pinta. Si mañana se cambia three.js por otro motor, Dart no se entera.
//
// Coordenadas: la simulación usa el plano XY de Blender (Z arriba). El GLB se
// exportó con Y arriba, así que three.x = sim.x y three.z = -sim.y.
import * as THREE from './vendor/three.module.js';
import { GLTFLoader } from './vendor/loaders/GLTFLoader.js';
import { createEngineSound } from './engine_sound.js';

const STRIDE = 7; // por coche: x, y, yaw, giro de ruedas, velocidad, derrape, flags
const FLAG_VISIBLE = 1;
const FLAG_WING_BROKEN = 2;
const FLAG_GRASS = 4;
const FLAG_GRAVEL = 8;
// alturas del GLB de la pista: el asfalto (y los pianos) está 12 cm sobre el pasto
const GROUND_Y = { road: 0.12, gravel: 0.05, grass: 0 };
const GROUND_FOLLOW = 15; // 1/s: al salirse, el coche baja al pasto en ~0,1 s
// más de ~1/16 de vuelta por fotograma y la llanta parece girar hacia atrás
// (efecto rueda de carreta): por encima de ~30 km/h el giro visible se topa
const MAX_SPIN_STEP = Math.PI / 8;
const SHADOW_SIZE = { length: 6.2, width: 2.7, opacity: 0.6 };
const TIRE_RADIUS = 0.36;
const REAR_AXLE = -1.8;
const REAR_TRACK = 0.8;
const CHASE = { back: 7.2, up: 2.3, look: 6, yawLag: 4.5 };
const SMOKE_SLIP = 3; // m/s de deslizamiento lateral a partir de los que sale humo
const SMOKE_RANGE = 140; // m: más lejos no se ve y solo gasta
const MAX_DEBRIS = 12;
const STALE_MS = 300; // sin poses nuevas en este tiempo (pausa, fin) el motor se calla
const CRASH_HEARING = 80; // m: choques más lejos del jugador no se oyen
const LOUDEST_CRASH = 20000; // N·s
const query = new URLSearchParams(location.search);

/** Mensajes a Dart (el canal solo existe dentro de la app). */
const send = (type, data = {}) => window.F1Bridge?.postMessage(JSON.stringify({ type, ...data }));

const renderer = new THREE.WebGLRenderer({ antialias: true, powerPreference: 'high-performance' });
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 1.5));
renderer.setSize(innerWidth, innerHeight);
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = THREE.PCFSoftShadowMap;
document.body.appendChild(renderer.domElement);

const scene = new THREE.Scene();
scene.background = verticalGradient(['#3d78c2', '#9cc3e6', '#dbe7ef']);
scene.fog = new THREE.Fog(0xc4d8e8, 350, 2200);
const camera = new THREE.PerspectiveCamera(60, innerWidth / innerHeight, 0.15, 5000);

scene.add(new THREE.HemisphereLight(0xdcecff, 0x4b5a38, 1.2));
const sun = new THREE.DirectionalLight(0xfff0d8, 2.8);
const SUN_DIR = new THREE.Vector3(-0.45, 1, 0.3).normalize();
sun.castShadow = true;
sun.shadow.mapSize.set(1024, 1024);
Object.assign(sun.shadow.camera, { left: -45, right: 45, top: 45, bottom: -45, near: 1, far: 400 });
sun.shadow.bias = -0.0004;
sun.shadow.normalBias = 0.03;
scene.add(sun, sun.target);

const glow = softDot();
const sparks = new Particles(400, { color: 0xffb040, size: 0.18, additive: true, map: glow });
const smoke = new Particles(500, { color: 0xd8d8d8, size: 2.4, additive: false, map: glow, alpha: 0.22 });
scene.add(sparks.points, smoke.points);

let cars = [];
let player = 0;
let frameMs = 1000 / 30;
let prev = null;
let curr = null;
let currAt = 0;
let cameraMode = 'chase';
let cameraYaw = null;
let shake = 0;
let cockpitEye = new THREE.Vector3(-0.4, 1.0, 0);
const debris = [];
let audio = null;
let engine = null;
let accel = 0;

window.F1 = {
  /** Carga pista y coches. cfg: { track, cars: [{ color }], player, hz } */
  async init(cfg) {
    try {
      player = cfg.player ?? 0;
      frameMs = 1000 / (cfg.hz ?? 30);
      const loader = new GLTFLoader();
      const [track, car] = await Promise.all([
        loader.loadAsync(`tracks/${cfg.track}.glb`),
        loader.loadAsync('car_game.glb'),
      ]);
      track.scene.traverse((o) => { if (o.isMesh) o.receiveShadow = true; });
      scene.add(track.scene);
      cockpitEye = eyeOf(car.scene);
      cars = cfg.cars.map((c) => makeCar(car.scene, c.color));
      cars.forEach((c) => scene.add(c.root));
      startSound();
      send('ready');
    } catch (e) {
      send('error', { message: String(e?.message ?? e) });
      throw e;
    }
  },

  /** Poses de la simulación: [x, y, yaw, steer, speed, slip, flags] × coches. */
  frame(data) {
    // las poses salen de la simulación a ritmo fijo: la aceleración se mide en tiempo de simulación
    const speed = (d) => d[player * STRIDE + 4];
    if (curr) accel = (speed(data) - speed(curr)) / (frameMs / 1000);
    prev = curr ?? data;
    curr = data;
    currAt = performance.now();
  },

  /** Un choque en (x, y) de la simulación con su impulso en N·s. */
  crash(x, y, impulse) {
    const n = Math.min(70, 10 + impulse / 900);
    for (let i = 0; i < n; i++) {
      const a = Math.random() * Math.PI * 2;
      const v = 4 + Math.random() * 10;
      sparks.spawn(x, 0.4, -y, Math.cos(a) * v, 2 + Math.random() * 5, Math.sin(a) * v, 0.3 + Math.random() * 0.5);
    }
    const me = cars[player]?.root.position;
    if (!me) return;
    const distance = me.distanceTo(new THREE.Vector3(x, 0, -y));
    if (distance < 15) shake = Math.min(0.8, shake + impulse / 25000);
    const loudness = Math.min(1, impulse / LOUDEST_CRASH) * Math.max(0, 1 - distance / CRASH_HEARING);
    if (loudness > 0.02) engine?.crash(loudness);
  },

  camera(mode) {
    cameraMode = mode;
    cameraYaw = null; // si no, al volver de la cabina la cámara gira alrededor del coche desde el ángulo viejo
    const helmet = cars[player]?.helmet ?? [];
    helmet.forEach((m) => { m.visible = mode !== 'cockpit'; });
  },
};

function makeCar(template, color) {
  const root = template.clone(true);
  let paint = null;
  const helmet = [];
  root.add(contactShadow());
  root.traverse((o) => {
    if (!o.isMesh || o.name === 'contact-shadow') return;
    o.castShadow = true;
    if (o.material.name === 'Pintura') {
      paint ??= Object.assign(o.material.clone(), { name: 'Pintura' });
      paint.color.set(color);
      o.material = paint;
    }
    if (o.material.name === 'Casco' || o.material.name === 'Visera') helmet.push(o);
  });
  const wheel = (k) => root.getObjectByName(`Wheel_${k}`);
  return {
    root,
    helmet,
    wheels: ['FL', 'FR', 'RL', 'RR'].map(wheel),
    steer: [root.getObjectByName('Steer_FL'), root.getObjectByName('Steer_FR')],
    wing: root.getObjectByName('FrontWing'),
    spin: 0,
    ground: GROUND_Y.road,
    speed: 0,
    slip: 0,
  };
}

/** Sombra suave pegada al suelo: sin ella el coche parece flotar sobre la pista. */
const shadowMaterial = new THREE.MeshBasicMaterial({
  color: 0x000000, map: softDot(), transparent: true, opacity: SHADOW_SIZE.opacity,
  depthWrite: false, polygonOffset: true, polygonOffsetFactor: -2,
});
function contactShadow() {
  const mesh = new THREE.Mesh(new THREE.PlaneGeometry(SHADOW_SIZE.length, SHADOW_SIZE.width), shadowMaterial);
  mesh.name = 'contact-shadow';
  mesh.rotation.x = -Math.PI / 2;
  mesh.position.y = 0.015;
  return mesh;
}

const groundOf = (flags) =>
  (flags & FLAG_GRASS ? GROUND_Y.grass : flags & FLAG_GRAVEL ? GROUND_Y.gravel : GROUND_Y.road);

/** Ojos del piloto: algo por encima del centro del casco. */
function eyeOf(template) {
  const box = new THREE.Box3();
  template.updateMatrixWorld(true);
  template.traverse((o) => { if (o.isMesh && o.material.name === 'Casco') box.expandByObject(o); });
  if (box.isEmpty()) return cockpitEye;
  const c = box.getCenter(new THREE.Vector3());
  return c.set(c.x, box.max.y + 0.06, c.z);
}

const lerp = (a, b, t) => a + (b - a) * t;
const wrap = (a) => Math.atan2(Math.sin(a), Math.cos(a));
const lerpAngle = (a, b, t) => a + wrap(b - a) * t;

function applyPoses(dt) {
  const t = Math.min(1, (performance.now() - currAt) / frameMs);
  cars.forEach((car, i) => {
    const o = i * STRIDE;
    const flags = curr[o + 6];
    car.root.visible = (flags & FLAG_VISIBLE) !== 0;
    if (!car.root.visible) return;
    car.ground += (groundOf(flags) - car.ground) * (1 - Math.exp(-GROUND_FOLLOW * dt));
    car.root.position.set(lerp(prev[o], curr[o], t), car.ground, -lerp(prev[o + 1], curr[o + 1], t));
    car.root.rotation.y = lerpAngle(prev[o + 2], curr[o + 2], t);
    const steer = lerp(prev[o + 3], curr[o + 3], t);
    car.steer.forEach((s) => { s.rotation.y = steer; });
    car.speed = curr[o + 4];
    car.slip = curr[o + 5];
    // el giro de las ruedas se integra aquí: a 30 Hz una rueda a fondo da más de media vuelta por pose
    const spin = (car.speed * dt) / TIRE_RADIUS;
    car.spin = (car.spin + Math.max(-MAX_SPIN_STEP, Math.min(MAX_SPIN_STEP, spin))) % (Math.PI * 2);
    car.wheels.forEach((w) => { w.rotation.z = -car.spin; });
    const broken = (flags & FLAG_WING_BROKEN) !== 0;
    if (broken && car.wing.visible) dropWing(car);
    car.wing.visible = !broken;
    car.root.updateMatrixWorld();
  });
}

/** El alerón roto se queda tirado en la pista donde se rompió. */
function dropWing(car) {
  const piece = car.wing.clone();
  car.wing.getWorldPosition(piece.position);
  car.wing.getWorldQuaternion(piece.quaternion);
  piece.position.y = car.ground + 0.05;
  piece.rotateY((Math.random() - 0.5) * 1.2);
  scene.add(piece);
  debris.push(piece);
  if (debris.length > MAX_DEBRIS) scene.remove(debris.shift());
  const p = piece.position;
  window.F1.crash(p.x, -p.z, 8000);
}

const rearWheel = new THREE.Vector3();
function emitSmoke() {
  for (const car of cars) {
    if (!car.root.visible || car.slip < SMOKE_SLIP) continue;
    if (car.root.position.distanceTo(camera.position) > SMOKE_RANGE) continue;
    for (const side of [-1, 1]) {
      if (Math.random() > Math.min(1, car.slip / 12)) continue;
      rearWheel.set(REAR_AXLE, 0.25, side * REAR_TRACK);
      car.root.localToWorld(rearWheel);
      smoke.spawn(rearWheel.x, rearWheel.y, rearWheel.z, Math.random() - 0.5, 0.8 + Math.random(), Math.random() - 0.5, 1.2 + Math.random());
    }
  }
}

const eye = new THREE.Vector3();
const target = new THREE.Vector3();
function updateCamera(dt) {
  const car = cars[player];
  if (!car) return;
  const p = car.root.position;
  const yaw = car.root.rotation.y;
  if (cameraMode === 'cockpit') {
    camera.position.copy(car.root.localToWorld(eye.copy(cockpitEye)));
    camera.lookAt(car.root.localToWorld(target.set(cockpitEye.x + 20, cockpitEye.y - 0.9, cockpitEye.z)));
    camera.fov = 72;
  } else {
    // solo el ángulo va con retraso: así la distancia al coche no cambia con la velocidad
    cameraYaw = cameraYaw === null ? yaw : lerpAngle(cameraYaw, yaw, 1 - Math.exp(-CHASE.yawLag * dt));
    const fx = Math.cos(cameraYaw);
    const fz = -Math.sin(cameraYaw);
    camera.position.set(p.x - fx * CHASE.back, CHASE.up, p.z - fz * CHASE.back);
    camera.lookAt(target.set(p.x + fx * CHASE.look, 1.0, p.z + fz * CHASE.look));
    camera.fov = 50 + Math.min(12, car.speed * 0.15);
  }
  if (shake > 0.002) {
    camera.position.x += (Math.random() - 0.5) * shake;
    camera.position.y += (Math.random() - 0.5) * shake;
    shake *= Math.exp(-6 * dt);
  }
  camera.updateProjectionMatrix();
  sun.position.copy(p).addScaledVector(SUN_DIR, 200);
  sun.target.position.copy(p);
}

const clock = new THREE.Clock();
const fpsLabel = query.has('debug') || query.has('demo') ? addFpsLabel() : null;
let fpsFrames = 0;
let fpsSince = performance.now();
renderer.setAnimationLoop(() => {
  const dt = Math.min(0.1, clock.getDelta());
  if (curr && cars.length) {
    applyPoses(dt);
    updateCamera(dt);
    emitSmoke();
  }
  const me = cars[player];
  const fresh = curr !== null && performance.now() - currAt < STALE_MS;
  engine?.update(me?.speed ?? 0, accel, fresh && me?.root.visible === true);
  sparks.update(dt, -9.8, 0.98);
  smoke.update(dt, 0.4, 0.96);
  renderer.render(scene, camera);
  countFps();
});

function countFps() {
  fpsFrames++;
  const now = performance.now();
  if (now - fpsSince < 2000) return;
  const fps = Math.round((fpsFrames * 1000) / (now - fpsSince));
  fpsFrames = 0;
  fpsSince = now;
  if (fpsLabel) {
    const gear = engine ? ` · ${engine.state.gear}ª ${Math.round(engine.state.rpm)} rpm` : '';
    fpsLabel.textContent = `${fps} FPS · audio ${audio?.state ?? 'no'}${gear}`;
  }
  send('fps', { fps, audio: audio?.state ?? 'no' });
}

/** El sonido es opcional: si WebAudio falta o falla, la carrera sigue en silencio (el FPS dice "audio no"). */
function startSound() {
  try {
    audio = new (window.AudioContext ?? window.webkitAudioContext)();
    engine = createEngineSound(audio);
    audio.resume().catch(() => {});
  } catch {
    audio = null;
    engine = null;
  }
}

// en la app el WebView puede sonar sin toque; en un navegador (modo ?demo) hace falta un clic
addEventListener('pointerdown', () => audio?.resume().catch(() => {}));

addEventListener('resize', () => {
  renderer.setSize(innerWidth, innerHeight);
  camera.aspect = innerWidth / innerHeight;
  camera.updateProjectionMatrix();
});

/** Nube de partículas con vida propia (chispas, humo) en un solo draw call. */
function Particles(max, { color, size, additive, map, alpha = 1 }) {
  const pos = new Float32Array(max * 3);
  const col = new Float32Array(max * 4);
  const vel = new Float32Array(max * 3);
  const life = new Float32Array(max);
  const ttl = new Float32Array(max).fill(1);
  const base = new THREE.Color(color);
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute('position', new THREE.BufferAttribute(pos, 3));
  geometry.setAttribute('color', new THREE.BufferAttribute(col, 4));
  const material = new THREE.PointsMaterial({
    size, map, vertexColors: true, transparent: true, depthWrite: false,
    blending: additive ? THREE.AdditiveBlending : THREE.NormalBlending,
  });
  this.points = new THREE.Points(geometry, material);
  this.points.frustumCulled = false;
  let next = 0;
  this.spawn = (x, y, z, vx, vy, vz, seconds) => {
    const i = next;
    next = (next + 1) % max;
    pos.set([x, y, z], i * 3);
    vel.set([vx, vy, vz], i * 3);
    life[i] = ttl[i] = seconds;
  };
  this.update = (dt, gravity, drag) => {
    for (let i = 0; i < max; i++) {
      if (life[i] <= 0) { col[i * 4 + 3] = 0; continue; }
      life[i] -= dt;
      vel[i * 3 + 1] += gravity * dt;
      for (let k = 0; k < 3; k++) {
        vel[i * 3 + k] *= drag;
        pos[i * 3 + k] += vel[i * 3 + k] * dt;
      }
      const floor = GROUND_Y.road + 0.02;
      if (pos[i * 3 + 1] < floor) { pos[i * 3 + 1] = floor; vel[i * 3 + 1] *= -0.3; }
      col.set([base.r, base.g, base.b, alpha * Math.max(0, life[i] / ttl[i])], i * 4);
    }
    geometry.attributes.position.needsUpdate = true;
    geometry.attributes.color.needsUpdate = true;
  };
}

function verticalGradient(stops) {
  const c = Object.assign(document.createElement('canvas'), { width: 2, height: 256 });
  const g = c.getContext('2d');
  const grad = g.createLinearGradient(0, 0, 0, 256);
  stops.forEach((s, i) => grad.addColorStop(i / (stops.length - 1), s));
  g.fillStyle = grad;
  g.fillRect(0, 0, 2, 256);
  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

function softDot() {
  const c = Object.assign(document.createElement('canvas'), { width: 64, height: 64 });
  const g = c.getContext('2d');
  const grad = g.createRadialGradient(32, 32, 0, 32, 32, 32);
  grad.addColorStop(0, 'rgba(255,255,255,1)');
  grad.addColorStop(1, 'rgba(255,255,255,0)');
  g.fillStyle = grad;
  g.fillRect(0, 0, 64, 64);
  return new THREE.CanvasTexture(c);
}

function addFpsLabel() {
  const el = Object.assign(document.createElement('div'), { id: 'fps' });
  document.body.appendChild(el);
  return el;
}

if (query.has('demo')) import('./demo.js').then((m) => m.runDemo(window.F1, query));
send('loaded');
