import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hubwork/main.dart';

void main() {
  testWidgets(
    'Login único aceita as credenciais do administrador sem preenchê-las',
    (tester) async {
      String? action;
      Map<String, dynamic>? body;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AuthForm(
              mode: 'login',
              busy: false,
              onMode: (_) {},
              onSubmit: (a, b) async {
                action = a;
                body = b;
                return true;
              },
            ),
          ),
        ),
      );
      expect(find.text('Acesso administrativo'), findsNothing);
      expect(find.text('Ainda não tenho conta. Cadastrar'), findsOneWidget);
      final fields = find.byType(TextFormField);
      expect(
        tester.widget<TextFormField>(fields.first).controller!.text,
        isEmpty,
      );
      expect(
        tester.widget<TextFormField>(fields.last).controller!.text,
        isEmpty,
      );
      await tester.enterText(fields.first, 'adm@gmail.com');
      await tester.enterText(fields.last, '123456');
      await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
      await tester.pumpAndSettle();
      expect(action, 'login');
      expect(body?.containsKey('portal'), isFalse);
      expect(body?['password'], '123456');
    },
  );
  testWidgets('Entrada cabe no celular e valida o login', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const HubWork(initialData: {'user': null}));
    await tester.pumpAndSettle();
    expect(find.text('Bem-vindo ao HubWork'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Entrar na minha conta'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
    await tester.pumpAndSettle();
    expect(find.text('Digite um e-mail válido.'), findsOneWidget);
    expect(find.text('Digite sua senha.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final width in [390.0, 1440.0]) {
    testWidgets('Cliente consulta e inicia reserva em largura $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        HubWork(
          initialData: {
            'user': {
              'id': 'test',
              'name': 'Lucas',
              'role': 'client',
              'notifications': 1,
            },
            'rooms': [
              {
                'id': 'room',
                'name': 'Sala Executiva A',
                'category': 'Executiva',
                'capacity': 6,
                'location': 'Caçapava',
                'description': 'Sala equipada',
                'price': 5000,
                'status': 'available',
                'image': '/assets/executiva.jpeg',
                'amenities': '["Wi-fi"]',
                'sensor': 'offline',
              },
            ],
            'bookings': [],
            'favorites': [],
            'notices': [],
            'tickets': [],
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Olá, Lucas!'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Ver detalhes'));
      await tester.tap(find.text('Ver detalhes'));
      await tester.pumpAndSettle();
      expect(find.text('Reservar sala'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Reservar sala'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reservar sala'));
      await tester.pumpAndSettle();
      expect(find.text('Reserve seu espaço'), findsOneWidget);
      await tester.ensureVisible(find.text('Continuar para pagamento'));
      await tester.tap(find.text('Continuar para pagamento'));
      await tester.pumpAndSettle();
      expect(find.text('Como você quer pagar?'), findsOneWidget);
      await tester.ensureVisible(find.text('PIX'));
      await tester.tap(find.text('PIX'));
      await tester.pumpAndSettle();
      expect(find.text('Confirmar reserva'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
