import 'dart:typed_data';

/// Fora do navegador não há seletor de arquivos.
Future<({Uint8List bytes, String type})?> pickPhoto() async => null;
