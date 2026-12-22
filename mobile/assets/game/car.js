// El monoplaza del juego (car_game.glb), compartido por la carrera (render.js)
// y el garaje del menú (garage.js): cargarlo y pintarlo con el color del equipo.
import * as THREE from './vendor/three.module.js';
import { GLTFLoader } from './vendor/loaders/GLTFLoader.js';

export const TIRE_RADIUS = 0.36;
// más de ~1/16 de vuelta por fotograma y la llanta parece girar hacia atrás
// (efecto rueda de carreta): por encima de ~30 km/h el giro visible se topa
const MAX_SPIN_STEP = Math.PI / 8;
const SHADOW_SIZE = { length: 6.2, width: 2.7, opacity: 0.6 };

export const loadGlb = (path) => new GLTFLoader().loadAsync(path);

/** Copia del coche con la pintura del equipo, y las piezas que se animan. */
export function makeCar(template, color) {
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
  };
}

/** Hace rodar las ruedas lo que avanzó el coche (m) en este fotograma. */
export function rollWheels(car, distance) {
  const step = Math.max(-MAX_SPIN_STEP, Math.min(MAX_SPIN_STEP, distance / TIRE_RADIUS));
  car.spin = (car.spin + step) % (Math.PI * 2);
  car.wheels.forEach((w) => { w.rotation.z = -car.spin; });
}

/** Punto blanco difuminado: sombras, chispas y humo. */
export function softDot() {
  const c = Object.assign(document.createElement('canvas'), { width: 64, height: 64 });
  const g = c.getContext('2d');
  const grad = g.createRadialGradient(32, 32, 0, 32, 32, 32);
  grad.addColorStop(0, 'rgba(255,255,255,1)');
  grad.addColorStop(1, 'rgba(255,255,255,0)');
  g.fillStyle = grad;
  g.fillRect(0, 0, 64, 64);
  return new THREE.CanvasTexture(c);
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
