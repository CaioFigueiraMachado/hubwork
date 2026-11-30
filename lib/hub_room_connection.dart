import 'hub_room_model.dart';
export 'hub_room_model.dart';

HubRoomConnection createHubRoomConnection(HubRoomReceiver receiver) =>
    _UnsupportedConnection();

class _UnsupportedConnection extends HubRoomConnection {
  @override
  void start() {
    connectionLabel = 'Disponível no Flutter Web';
    notifyListeners();
  }

  @override
  void reconnect() => start();
  @override
  void stop() {}
}
