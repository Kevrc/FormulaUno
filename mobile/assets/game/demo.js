// Modo ?demo (solo navegador): 12 coches siguen la línea ideal del JSON de Blender
// sin Dart, para ajustar luces, cámara y partículas sin compilar la app.
// Teclas: C cambia de cámara. Parámetros: ?demo&track=trk-volcan
const COLORS = ['#d7263d', '#d7263d', '#1b4dd8', '#1b4dd8', '#f4b400', '#f4b400',
  '#ff7a00', '#ff7a00', '#00a19a', '#00a19a', '#7b2ff7', '#7b2ff7'];
const HZ = 30;
const WHEELBASE = 3.6;
const START_DELAY_S = 2;

export async function runDemo(F1, query) {
  const id = query.get('track') ?? 'trk-andino';
  const track = await (await fetch(`tracks/${id}.json`)).json();
  await F1.init({ track: id, cars: COLORS.map((color) => ({ color })), player: 9, hz: HZ });
  const n = track.pts.length;
  const cars = track.grid.map(([x, y], k) => {
    const i = nearest(track, x, y);
    return { d: i, lateral: lateralOf(track, i, x, y), skill: 0.9 + 0.006 * (12 - k) };
  });
  let t = 0;
  let cam = 'chase';
  addEventListener('keydown', (e) => {
    if (e.key !== 'c') return;
    cam = cam === 'chase' ? 'cockpit' : 'chase';
    F1.camera(cam);
  });
  setInterval(() => {
    t += 1 / HZ;
    const frame = [];
    cars.forEach((car, k) => {
      const i = Math.floor(car.d) % n;
      const v = t < START_DELAY_S ? 0 : track.speed[i] * car.skill;
      car.d = (car.d + (v / HZ) / track.step) % n;
      car.lateral *= 0.995;
      const [px, py] = track.pts[i];
      const [qx, qy] = track.pts[(i + 1) % n];
      const yaw = Math.atan2(qy - py, qx - px);
      const lat = car.lateral + Math.sin(t * 0.7 + k) * 0.8;
      const slip = Math.abs(track.kappa[i]) * v * v > 25 ? 6 : 0;
      const wing = k === 9 && t > 10 ? 2 : 0; // a los 10 s el jugador pierde el alerón
      frame.push(px - Math.sin(yaw) * lat, py + Math.cos(yaw) * lat, yaw,
        Math.atan(WHEELBASE * track.kappa[i]), v, slip, 1 | wing);
    });
    F1.frame(frame);
    if (Math.floor(t * HZ) % (HZ * 4) === 0 && t > START_DELAY_S) {
      F1.crash(frame[9 * 7], frame[9 * 7 + 1], 12000);
    }
  }, 1000 / HZ);
}

function nearest(track, x, y) {
  let best = 0;
  let bestD = Infinity;
  track.pts.forEach(([px, py], i) => {
    const d = (px - x) ** 2 + (py - y) ** 2;
    if (d < bestD) { bestD = d; best = i; }
  });
  return best;
}

function lateralOf(track, i, x, y) {
  const [px, py] = track.pts[i];
  const [qx, qy] = track.pts[(i + 1) % track.pts.length];
  const yaw = Math.atan2(qy - py, qx - px);
  return -(x - px) * Math.sin(yaw) + (y - py) * Math.cos(yaw);
}
