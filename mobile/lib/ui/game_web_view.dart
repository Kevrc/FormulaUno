import 'package:flutter/material.dart';
import 'package:formula_uno/data/game_asset_server.dart';
import 'package:formula_uno/ui/game_theme.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

/// Ejecuta JavaScript en la página. En pruebas se cambia por uno falso.
typedef JsRunner = Future<void> Function(String javascript);

/// Un color de Flutter como lo entiende three.js: `#rrggbb`.
String cssHex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// WebView para una página de `assets/game` (la carrera o el garaje), servida
/// en 127.0.0.1 por [GameAssetServer]. La página habla con Dart por [channel] y
/// no puede navegar fuera de su origen. Se devuelve sin cargar, para que quien
/// la abre conecte su [JsRunner] antes del primer mensaje de la página.
/// Lanza `SocketException` si el servidor local no arranca.
Future<(WebViewController, Uri)> openGamePage({
  required String path,
  required String channel,
  required void Function(String message) onMessage,
  Map<String, String>? query,
}) async {
  final server = await GameAssetServer.shared();
  final page = server.uri(path, query);
  final web = WebViewController.fromPlatformCreationParams(_soundParams())
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setBackgroundColor(asphalt)
    ..addJavaScriptChannel(
      channel,
      onMessageReceived: (m) => onMessage(m.message),
    )
    ..setNavigationDelegate(
      NavigationDelegate(
        // solo la página del juego: nada de enlaces a internet
        onNavigationRequest: (r) => Uri.parse(r.url).origin == page.origin
            ? NavigationDecision.navigate
            : NavigationDecision.prevent,
      ),
    );
  final platform = web.platform;
  if (platform is AndroidWebViewController) {
    await platform.setMediaPlaybackRequiresUserGesture(false);
  }
  return (web, page);
}

/// El motor suena sin tocar la página: los toques van a los controles de
/// Flutter que hay encima, así que el WebView nunca recibe un gesto.
PlatformWebViewControllerCreationParams _soundParams() =>
    WebViewPlatform.instance is WebKitWebViewPlatform
    ? WebKitWebViewControllerCreationParams(
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      )
    : const PlatformWebViewControllerCreationParams();
