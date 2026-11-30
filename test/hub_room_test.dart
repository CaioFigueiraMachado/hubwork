import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hubwork/design.dart';
import 'package:hubwork/hub_room_model.dart';
import 'package:hubwork/hub_room_panel.dart';
import 'package:hubwork/main.dart';
import 'fixtures.dart';

class FakeConnection extends HubRoomConnection {
  @override
  void start() {}
  @override
  void reconnect() {}
  @override
  void stop() {}
}

void main() {
  test('Reconhece somente as três mensagens reais do sketch', () {
    expect(
      parseHubRoomMessage('Sala 01 | EM USO | Check-in confirmado'),
      HubRoomState.occupied,
    );
    expect(
      parseHubRoomMessage('Sala 01 | MOVIMENTO DETECTADO | Sem check-in'),
      HubRoomState.motion,
    );
    expect(
      parseHubRoomMessage('Sala 01 | SEM USO CONFIRMADO | Sem movimento'),
      HubRoomState.unconfirmed,
    );
    expect(parseHubRoomMessage('Sala 01 | LIVRE'), isNull);
    expect(
      parseHubRoomMessage('Sala 02 | EM USO | Check-in confirmado'),
      isNull,
    );
  });

  for (final role in ['admin', 'client', 'professional']) {
    testWidgets(
      'Integração MQTT aparece somente no dashboard do administrador: $role',
      (t) async {
        t.view.physicalSize = const Size(1440, 1200);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        await t.pumpWidget(HubWork(initialData: fixture(role)));
        await t.pumpAndSettle();
        expect(
          find.byType(HubRoomPanel),
          role == 'admin' ? findsOneWidget : findsNothing,
        );
        expect(t.takeException(), isNull);
      },
    );
  }

  for (final retained in [true, false]) {
    for (final width in [390.0, 1440.0]) {
      testWidgets(
        'Retain=$retained em $width: origem clara e vínculo editável',
        (t) async {
          t.view.physicalSize = Size(width, 1600);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          if (retained && width == 390) {
            t.platformDispatcher.textScaleFactorTestValue = 2;
            addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          }
          final connection = FakeConnection()
            ..connected = true
            ..subscribed = true
            ..connectionLabel = 'Recebendo mensagens'
            ..reading = HubRoomReading(
              payload: 'Sala 01 | MOVIMENTO DETECTADO | Sem check-in',
              state: HubRoomState.motion,
              receivedAt: DateTime.now().toUtc(),
              retained: retained,
            );
          addTearDown(connection.dispose);
          String? linked;
          final rooms = List<Map<String, dynamic>>.from(
            fixture('admin')['rooms'],
          );
          await t.pumpWidget(
            MaterialApp(
              theme: hubTheme(),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: HubRoomPanel(
                    connection: connection,
                    config: {'roomId': 'room'},
                    rooms: rooms,
                    bookings: const [],
                    saving: false,
                    onReconnect: () {},
                    onLink: (id) async {
                      linked = id;
                      return true;
                    },
                  ),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          expect(find.text('Movimento sem check-in'), findsOneWidget);
          expect(
            find.text(
              retained
                  ? 'Última mensagem guardada pelo broker'
                  : 'Mensagem recebida ao vivo',
            ),
            findsOneWidget,
          );
          expect(find.text('Sensor conectado'), findsNothing);
          await t.ensureVisible(find.text('Salvar vínculo'));
          await t.tap(find.text('Salvar vínculo'));
          await t.pumpAndSettle();
          expect(linked, 'room');
          expect(t.takeException(), isNull);
        },
      );
    }
  }
}
