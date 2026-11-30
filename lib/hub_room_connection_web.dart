import 'dart:async';
import 'dart:math';
import 'package:mqtt_client/mqtt_browser_client.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'hub_room_model.dart';
export 'hub_room_model.dart';

HubRoomConnection createHubRoomConnection(HubRoomReceiver receiver) =>
    _BrowserConnection(receiver);

class _BrowserConnection extends HubRoomConnection {
  final HubRoomReceiver receiver;
  MqttBrowserClient? _client;
  StreamSubscription<List<MqttReceivedMessage<MqttMessage>>>? _updates;
  Timer? _retry;
  bool _running = false;
  int _generation = 0;
  _BrowserConnection(this.receiver);

  @override
  void start() {
    if (_running) return;
    _running = true;
    unawaited(_connect());
  }

  Future<void> _connect() async {
    final generation = ++_generation;
    final id =
        'hub-adm-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(65536)}';
    final client =
        MqttBrowserClient(hubRoomBroker, id, maxConnectionAttempts: 1)
          ..port = hubRoomBrokerPort
          ..setProtocolV311()
          ..logging(on: false)
          ..keepAlivePeriod = 20
          ..disconnectOnNoResponsePeriod = 30
          ..connectTimeoutPeriod = 8000
          ..websocketProtocols = MqttClientConstants.protocolsSingleDefault
          ..connectionMessage = MqttConnectMessage()
              .withClientIdentifier(id)
              .startClean();
    _client = client;
    connected = false;
    subscribed = false;
    error = null;
    connectionLabel = 'Conectando ao broker';
    notifyListeners();
    client.onSubscribed = (topic) {
      if (!_running || generation != _generation) return;
      subscribed = true;
      connectionLabel = 'Recebendo mensagens';
      notifyListeners();
    };
    client.onSubscribeFail = (topic) {
      if (!_running || generation != _generation) return;
      error = 'Não foi possível assinar o tópico da Sala 01.';
      client.disconnect();
    };
    client.onDisconnected = () {
      if (!_running || generation != _generation) return;
      connected = false;
      subscribed = false;
      connectionLabel = 'Sem conexão com o broker';
      notifyListeners();
      _scheduleRetry();
    };
    try {
      await client.connect().timeout(const Duration(seconds: 12));
      if (!_running || generation != _generation) {
        client.disconnect();
        return;
      }
      if (client.connectionStatus?.state != MqttConnectionState.connected) {
        throw StateError('Broker indisponível');
      }
      connected = true;
      connectionLabel = 'Assinando tópico da Sala 01';
      _updates = client.updates!.listen((batch) {
        for (final item in batch) {
          if (!_running ||
              generation != _generation ||
              item.topic != hubRoomTopic) {
            continue;
          }
          final message = item.payload as MqttPublishMessage;
          final payload = MqttPublishPayload.bytesToStringAsString(
            message.payload.message,
          );
          final state = parseHubRoomMessage(payload);
          if (state == null) {
            error = 'Mensagem não reconhecida. Confira o sketch do ESP32.';
            notifyListeners();
            continue;
          }
          error = null;
          reading = HubRoomReading(
            payload: payload.trim(),
            state: state,
            receivedAt: DateTime.now().toUtc(),
            retained: message.header?.retain ?? false,
          );
          receiver(reading!);
          notifyListeners();
        }
      });
      client.subscribe(hubRoomTopic, MqttQos.atMostOnce);
      notifyListeners();
    } catch (_) {
      if (!_running || generation != _generation) return;
      client.disconnect();
      connected = false;
      subscribed = false;
      connectionLabel = 'Sem conexão com o broker';
      error =
          'Verifique a internet. Uma nova tentativa será feita em 10 segundos.';
      notifyListeners();
      _scheduleRetry();
    }
  }

  void _scheduleRetry() {
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 10), () {
      if (_running) {
        _updates?.cancel();
        _updates = null;
        unawaited(_connect());
      }
    });
  }

  @override
  void reconnect() {
    stop();
    start();
  }

  @override
  void stop() {
    _running = false;
    ++_generation;
    _retry?.cancel();
    _updates?.cancel();
    _updates = null;
    _client?.disconnect();
    _client = null;
    connected = false;
    subscribed = false;
    connectionLabel = 'Aguardando conexão';
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
