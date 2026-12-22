import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:formula_uno/ui/game_theme.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';

/// Visor 3D del monoplaza. El GLB va dentro de la app (funciona en modo avión).
/// Si el archivo falta, o model-viewer avisa de que no pudo cargarlo, se muestra una
/// imagen fija; registrar vueltas no depende de este widget.
class CarViewer extends StatefulWidget {
  const CarViewer({
    super.key,
    this.modelAsset = 'assets/models/car.glb',
    this.fallbackAsset = 'assets/images/car.png',
  });

  final String modelAsset;
  final String fallbackAsset;

  @override
  State<CarViewer> createState() => _CarViewerState();
}

class _CarViewerState extends State<CarViewer> {
  late final Future<bool> _modelAvailable = _assetExists(widget.modelAsset);
  bool _failedToRender = false;

  static Future<bool> _assetExists(String asset) async {
    try {
      await rootBundle.load(asset);
      return true;
    } on FlutterError {
      return false; // rootBundle avisa así de un asset que no está en el paquete
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _modelAvailable,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.data != true || _failedToRender) return _fallback();
        return ModelViewer(
          id: 'car',
          src: widget.modelAsset,
          alt: 'Monoplaza de Fórmula Uno en 3D',
          ar: false,
          autoRotate: true,
          cameraControls: true,
          // el visor es ancho y bajo: acercar para que el coche lo llene
          cameraOrbit: '30deg 76deg 72%',
          interactionPrompt: InteractionPrompt.none,
          shadowIntensity: 1,
          backgroundColor: asphalt,
          // model-viewer dispara "error" si el GLB está dañado: se cambia a la imagen.
          relatedJs:
              "document.getElementById('car')"
              ".addEventListener('error', () => ModelError.postMessage('error'));",
          javascriptChannels: {
            JavascriptChannel(
              'ModelError',
              onMessageReceived: (_) {
                if (mounted) setState(() => _failedToRender = true);
              },
            ),
          },
        );
      },
    );
  }

  Widget _fallback() => Image.asset(
    widget.fallbackAsset,
    fit: BoxFit.contain,
    semanticLabel: 'Imagen del monoplaza',
    errorBuilder: (_, _, _) =>
        const Center(child: Icon(Icons.directions_car, size: 96)),
  );
}
