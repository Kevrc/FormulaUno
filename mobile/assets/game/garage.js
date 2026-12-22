// Garaje del menú. El monoplaza del equipo elegido entra rodando, frena (el morro
// se hunde y rebota) y se balancea en la plataforma; al cambiar de equipo el
// anterior acelera y se va. Dart (GarageView) manda Garage.init({ color }) y,
// en cada cambio, Garage.show(color, dir): dir 1 = entra por la derecha.
import * as THREE from './vendor/three.module.js';
import { loadGlb, makeCar, rollWheels } from './car.js';

const OFFSTAGE = 13; // m desde el centro: fuera de cuadro
const ENTER_S = 1.1; // entra y frena hasta parar en el centro
const EXIT_S = 0.45; // el anterior acelera y se va
const SETTLE_S = 0.7; // rebote del morro al parar
const DIVE = 0.04; // rad que se hunde el morro al frenar
const SWAY = 0.45; // rad de balanceo en la plataforma (~26°)
const SWAY_RATE = 0.5; // rad/s de la fase del balanceo: una ida y vuelta cada ~12 s
const SWAY_IN_S = 1.5; // el balanceo arranca suave tras parar
const SPAN = 9; // m que tienen que caber a lo ancho: el coche y aire a los lados
const PLATFORM_Y = 0.06;
const RED = 0xe10600;

const send = (type, data = {}) => window.GarageBridge?.postMessage(JSON.stringify({ type, ...data }));

const renderer = new THREE.WebGLRenderer({ antialias: true });
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
renderer.setSize(innerWidth, innerHeight);
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = THREE.PCFSoftShadowMap;
document.body.appendChild(renderer.domElement);

const scene = new THREE.Scene();
scene.background = new THREE.Color(0x0b0d12);
scene.fog = new THREE.Fog(0x0b0d12, 14, 30);
scene.environment = studioReflections();
const camera = new THREE.PerspectiveCamera(28, innerWidth / innerHeight, 0.1, 100);

scene.add(new THREE.HemisphereLight(0xdfe8ff, 0x15181f, 0.8));
const key = new THREE.DirectionalLight(0xffffff, 2.4);
key.position.set(3, 9, 6);
key.castShadow = true;
key.shadow.mapSize.set(1024, 1024);
Object.assign(key.shadow.camera, { left: -5, right: 5, top: 5, bottom: -5, near: 1, far: 25 });
const rim = new THREE.DirectionalLight(0xff3a24, 1.1); // contraluz rojo: el color del juego
rim.position.set(-1, 4, -10);
scene.add(key, rim);

const floor = new THREE.Mesh(
  new THREE.PlaneGeometry(80, 80),
  new THREE.MeshStandardMaterial({ color: 0x10131a, roughness: 0.92 }),
);
floor.rotation.x = -Math.PI / 2;
floor.receiveShadow = true;
const platform = new THREE.Mesh(
  new THREE.CylinderGeometry(3.7, 3.8, PLATFORM_Y, 72),
  new THREE.MeshStandardMaterial({ color: 0x1c212c, roughness: 0.35, metalness: 0.2 }),
);
platform.position.y = PLATFORM_Y / 2;
platform.receiveShadow = true;
const ring = new THREE.Mesh(new THREE.RingGeometry(3.72, 3.86, 96), new THREE.MeshBasicMaterial({ color: RED }));
ring.rotation.x = -Math.PI / 2;
ring.position.y = PLATFORM_Y + 0.003;
scene.add(floor, platform, ring);

let template = null;
let wanted = null; // { color, dir } pedido antes de que cargara el coche
let shownColor = null;
const actors = [];

window.Garage = {
  /** Carga el coche y lo hace entrar. cfg: { color } */
  async init(cfg) {
    try {
      template = (await loadGlb('car_game.glb')).scene;
      show(wanted?.color ?? cfg.color, wanted?.dir ?? 1);
      send('ready');
    } catch (e) {
      send('error', { message: String(e?.message ?? e) });
    }
  },
  show(color, dir) {
    if (template) show(color, dir);
    else wanted = { color, dir };
  },
  /** Con el menú tapado (en carrera) no se dibuja: ahorra batería y GPU. */
  pause(paused) {
    renderer.setAnimationLoop(paused ? null : loop);
    clock.getDelta();
  },
};

function show(color, dir) {
  if (color === shownColor) return;
  shownColor = color;
  const side = dir < 0 ? -1 : 1;
  let wait = 0;
  for (const a of [...actors]) {
    if (a.phase === 'wait') { // nunca llegó a verse
      scene.remove(a.car.root);
      actors.splice(actors.indexOf(a), 1);
      continue;
    }
    if (a.phase === 'exit') continue;
    Object.assign(a, { phase: 'exit', t: 0, x0: a.x, yaw0: a.yaw });
    // si se va por el lado por el que entra el nuevo, el nuevo espera a que salga
    wait = Math.max(wait, a.heading === side ? EXIT_S : EXIT_S * 0.4);
  }
  const car = makeCar(template, color);
  car.root.visible = false;
  scene.add(car.root);
  // de la derecha (+x) avanza hacia -x: rumbo π; de la izquierda, rumbo 0
  const base = side > 0 ? Math.PI : 0;
  actors.push({ car, phase: 'wait', t: -wait, x: side * OFFSTAGE, base, yaw: base, heading: -side });
}

const ease = { out: (p) => 1 - (1 - p) ** 3, in: (p) => p * p };

function animate(a, dt) {
  a.t += dt;
  const before = a.x;
  if (a.phase === 'wait' && a.t >= 0) Object.assign(a, { phase: 'enter', t: 0 });
  if (a.phase === 'enter') {
    const p = Math.min(1, a.t / ENTER_S);
    a.x = -a.heading * OFFSTAGE * (1 - ease.out(p));
    a.pitch = -DIVE * (1 - p); // frena más fuerte al principio
    if (p === 1) Object.assign(a, { phase: 'idle', t: 0, sway: 0 });
  } else if (a.phase === 'idle') {
    const settle = a.t < SETTLE_S ? DIVE * 0.4 * Math.sin((a.t / SETTLE_S) * Math.PI * 2) * (1 - a.t / SETTLE_S) : 0;
    a.pitch = settle;
    // la primera vez gira el morro hacia la cámara
    const toward = a.base === 0 ? -1 : 1;
    const ramp = Math.min(1, a.t / SWAY_IN_S);
    a.yaw = a.base + toward * SWAY * ramp * Math.sin(a.t * SWAY_RATE);
  } else if (a.phase === 'exit') {
    const p = Math.min(1, a.t / EXIT_S);
    a.x = a.x0 + a.heading * OFFSTAGE * 1.3 * ease.in(p);
    a.yaw = a.yaw0 + (a.base - a.yaw0) * Math.min(1, p * 2); // endereza mientras sale
    a.pitch = DIVE * 0.5 * Math.sin(p * Math.PI); // acelera: el morro sube
    if (p === 1) {
      scene.remove(a.car.root);
      actors.splice(actors.indexOf(a), 1);
      return;
    }
  }
  const root = a.car.root;
  root.visible = a.phase !== 'wait';
  root.position.set(a.x, PLATFORM_Y, 0);
  root.rotation.set(0, a.yaw, a.pitch ?? 0);
  rollWheels(a.car, Math.abs(a.x - before));
}

// WKWebView no siempre avisa con 'resize' al girar el teléfono (al volver de la
// carrera, en horizontal): el tamaño se mira cada fotograma
let viewW = 0;
let viewH = 0;
function fit() {
  if (innerWidth === viewW && innerHeight === viewH) return;
  viewW = innerWidth;
  viewH = innerHeight;
  const aspect = innerWidth / innerHeight;
  const half = THREE.MathUtils.degToRad(camera.fov / 2);
  const distance = Math.max(SPAN / 2 / (Math.tan(half) * aspect), 2 / Math.tan(half));
  camera.aspect = aspect;
  camera.position.set(0, 0.35 + distance * 0.16, distance);
  camera.lookAt(0, 0.45, 0);
  camera.updateProjectionMatrix();
  renderer.setSize(innerWidth, innerHeight);
}

/** Reflejos de estudio para la pintura: una esfera oscura con dos paneles de luz. */
function studioReflections() {
  const room = new THREE.Scene();
  room.add(new THREE.Mesh(
    new THREE.SphereGeometry(20, 24, 12),
    new THREE.MeshBasicMaterial({ color: 0x1a1e27, side: THREE.BackSide }),
  ));
  for (const [x, z] of [[-6, 4], [7, -3]]) {
    const panel = new THREE.Mesh(new THREE.PlaneGeometry(10, 3), new THREE.MeshBasicMaterial({ color: 0xffffff }));
    panel.position.set(x, 9, z);
    panel.lookAt(0, 0, 0);
    room.add(panel);
  }
  return new THREE.PMREMGenerator(renderer).fromScene(room, 0.04).texture;
}

const clock = new THREE.Clock();
function loop() {
  const dt = Math.min(0.05, clock.getDelta());
  fit();
  for (const a of [...actors]) animate(a, dt);
  renderer.render(scene, camera);
}

fit();
renderer.setAnimationLoop(loop);

// para probar en un navegador: garage.html?demo, y ←/→ cambian de equipo
const query = new URLSearchParams(location.search);
if (query.has('demo')) {
  const colors = ['#d7263d', '#1b4dd8', '#f4b400', '#ff7a00', '#00a19a', '#7b2ff7'];
  let i = 0;
  window.Garage.init({ color: colors[i] });
  addEventListener('keydown', (e) => {
    const step = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0;
    if (!step) return;
    i = (i + step + colors.length) % colors.length;
    window.Garage.show(colors[i], step);
  });
}
send('loaded');
