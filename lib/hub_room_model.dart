import 'package:flutter/foundation.dart';

const hubRoomTopic = 'hubwork/bigodinho/7f47b037/sala01/estado';

// Broker usado pelo ESP32 no Wokwi: test.mosquitto.org pela porta TCP 1883.
// O navegador não pode abrir 1883 diretamente; ele usa o WebSocket seguro WSS.
const hubRoomBroker = 'wss://test.mosquitto.org:8081/mqtt';
const hubRoomBrokerPort = 8081;

enum HubRoomState { occupied, motion, unconfirmed }

HubRoomState? parseHubRoomMessage(String payload) => switch (payload.trim()) {
  'Sala 01 | EM USO | Check-in confirmado' => HubRoomState.occupied,
  'Sala 01 | MOVIMENTO DETECTADO | Sem check-in' => HubRoomState.motion,
  'Sala 01 | SEM USO CONFIRMADO | Sem movimento' => HubRoomState.unconfirmed,
  _ => null,
};

String hubRoomStateLabel(HubRoomState? state) => switch (state) {
  HubRoomState.occupied => 'Em uso',
  HubRoomState.motion => 'Movimento sem check-in',
  HubRoomState.unconfirmed => 'Sem uso confirmado',
  null => 'Aguardando primeira mensagem',
};

class HubRoomReading {
  final String payload;
  final HubRoomState state;
  final DateTime receivedAt;
  final bool retained;
  const HubRoomReading({
    required this.payload,
    required this.state,
    required this.receivedAt,
    required this.retained,
  });
  static HubRoomReading? fromJson(Map<String, dynamic>? json) {
    if (json == null || json['payload'] is! String) return null;
    final state = parseHubRoomMessage(json['payload']);
    final time = DateTime.tryParse(json['receivedAt'] ?? '');
    if (state == null || time == null) return null;
    return HubRoomReading(
      payload: json['payload'],
      state: state,
      receivedAt: time,
      retained: json['retained'] == true,
    );
  }
}

/// Broker connectivity and device occupancy are independent.
abstract class HubRoomConnection extends ChangeNotifier {
  String connectionLabel = 'Aguardando conexão';
  bool connected = false;
  bool subscribed = false;
  HubRoomReading? reading;
  String? error;
  void start();
  void reconnect();
  void stop();
}

typedef HubRoomReceiver = void Function(HubRoomReading reading);
