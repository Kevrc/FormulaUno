# three.js r188 (MIT) copiado tal cual

Viene del paquete npm `three@0.188.0`: `build/three.core.js` y `build/three.module.js`,
`examples/jsm/loaders/GLTFLoader.js` y `examples/jsm/utils/{BufferGeometryUtils,SkeletonUtils}.js`.

El único cambio es el import de `'three'` en los tres archivos de `loaders/` y `utils/`, que apunta
a `'../three.module.js'`. Así no hace falta un import map, que el WebView de iOS 15 no soporta.
Va dentro de la app (sin CDN) para que el juego funcione en modo avión.
