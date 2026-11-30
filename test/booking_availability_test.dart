import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hubwork/booking_flow.dart';
import 'package:hubwork/design.dart';

void main() {
  testWidgets(
    'Reserva respeita horários ocupados e revisa o valor antes de confirmar',
    (t) async {
      t.view.physicalSize = const Size(1100, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final n = DateTime.now()
          .toUtc()
          .subtract(const Duration(hours: 3))
          .add(const Duration(days: 1));
      final occupied = DateTime.utc(n.year, n.month, n.day, 12);
      Map<String, dynamic>? submitted;
      await t.pumpWidget(
        MaterialApp(
          theme: hubTheme(),
          locale: const Locale('pt', 'BR'),
          supportedLocales: const [Locale('pt', 'BR')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: BookingFlow(
              room: {
                'id': 'r',
                'name': 'Sala Executiva',
                'location': 'Caçapava',
                'price': 5000,
              },
              loadSlots: (_) async => [
                {
                  'start': occupied.toIso8601String(),
                  'end': occupied
                      .add(const Duration(hours: 2))
                      .toIso8601String(),
                },
              ],
              onConfirm: (v) async {
                submitted = v;
                return 'HW-TESTE';
              },
              onSuccess: () {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      OutlinedButton slot(String value) =>
          t.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, value));
      expect(slot('09:00').onPressed, isNull);
      expect(slot('10:00').onPressed, isNull);
      expect(slot('11:00').onPressed, isNotNull);
      await t.tap(find.byType(DropdownButtonFormField<int>));
      await t.pumpAndSettle();
      await t.tap(find.text('2 horas').last);
      await t.pumpAndSettle();
      expect(slot('08:00').onPressed, isNull);
      await t.tap(find.text('11:00'));
      await t.tap(find.text('Continuar para pagamento'));
      await t.pumpAndSettle();
      expect(find.text('Como você quer pagar?'), findsOneWidget);
      expect(find.text('R\$\u00a0100,00'), findsWidgets);
      // Cartão é a opção inicial: com dados inválidos nada é enviado.
      await t.ensureVisible(find.text('Pagar R\$\u00a0100,00'));
      await t.tap(find.text('Pagar R\$\u00a0100,00'));
      await t.pumpAndSettle();
      expect(find.text('Confira o número do cartão.'), findsOneWidget);
      expect(submitted, isNull);
      await t.enterText(
        find.widgetWithText(TextFormField, 'Número do cartão'),
        '4242424242424242',
      );
      await t.enterText(
        find.widgetWithText(TextFormField, 'Nome impresso no cartão'),
        'LUCAS SILVA',
      );
      await t.enterText(find.widgetWithText(TextFormField, 'Validade'), '1230');
      await t.enterText(find.widgetWithText(TextFormField, 'CVV'), '123');
      await t.pumpAndSettle();
      expect(find.text('Visa'), findsOneWidget);
      await t.ensureVisible(find.text('Pagar R\$\u00a0100,00'));
      await t.tap(find.text('Pagar R\$\u00a0100,00'));
      await t.pumpAndSettle();
      expect(submitted!['payment'], 'Cartão Visa final 4242');
      expect(find.text('Código da reserva: HW-TESTE'), findsOneWidget);
      expect(submitted!['roomId'], 'r');
      expect(
        DateTime.parse(
          submitted!['end'],
        ).difference(DateTime.parse(submitted!['start'])),
        const Duration(hours: 2),
      );
      expect(t.takeException(), isNull);
    },
  );
}
