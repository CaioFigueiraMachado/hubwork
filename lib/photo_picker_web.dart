import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

/// Abre o seletor de imagens do navegador e devolve o arquivo escolhido.
Future<({Uint8List bytes, String type})?> pickPhoto() {
  final done = Completer<({Uint8List bytes, String type})?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/png,image/jpeg,image/webp,image/gif';
  input.onchange = (web.Event _) {
    final file = input.files?.item(0);
    if (file == null) {
      if (!done.isCompleted) done.complete(null);
      return;
    }
    file.arrayBuffer().toDart.then(
      (buffer) {
        if (!done.isCompleted) {
          done.complete((bytes: buffer.toDart.asUint8List(), type: file.type));
        }
      },
      onError: (_) {
        if (!done.isCompleted) done.complete(null);
      },
    );
  }.toJS;
  input.addEventListener(
    'cancel',
    (web.Event _) {
      if (!done.isCompleted) done.complete(null);
    }.toJS,
  );
  input.click();
  return done.future;
}
