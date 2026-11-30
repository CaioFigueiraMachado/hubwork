import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hubwork/main.dart';
import 'package:hubwork/design.dart';
import 'fixtures.dart';

void main() {
  setUpAll(() async {
    await (FontLoader(
      'Jost',
    )..addFont(rootBundle.load('fonts/Jost.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  Future<void> capture(WidgetTester t, GlobalKey key, String name) async {
    final dir = Platform.environment['HUBWORK_CAPTURE_DIR'];
    if (dir == null) return;
    await t.runAsync(() async {
      for (final asset in [
        'assets/logo-full.png',
        'assets/logo-mark.png',
        'assets/sala-detalhe.jpeg',
        'assets/executiva.jpeg',
        'assets/consultorio.jpeg',
        'assets/estudio.jpeg',
      ]) {
        await precacheImage(AssetImage(asset), t.element(find.byType(HubWork)));
      }
    });
    await t.pumpAndSettle();
    await t.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(dir).create(recursive: true);
      await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  for (final width in [390.0, 1440.0]) {
    for (final role in ['client', 'professional', 'admin']) {
      testWidgets('Navegação e telas do perfil $role em $width', (t) async {
        t.view.physicalSize = Size(width, 1000);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final key = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: HubWork(initialData: fixture(role)),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(
          find.text('Dashboards').hitTestable(),
          role == 'admin' ? findsWidgets : findsNothing,
        );
        await capture(t, key, '${role}_${width.toInt()}_inicio');
        final pages = role == 'client'
            ? [
                'Buscar salas',
                'Minhas reservas',
                'Histórico',
                'Favoritos',
                'Hub Room',
                'Perfil',
                'Ajuda e suporte',
              ]
            : role == 'professional'
            ? [
                'Minhas salas',
                'Agenda',
                'Ganhos',
                'Hub Room',
                'Perfil',
                'Ajuda e suporte',
              ]
            : [
                'Dashboards',
                'Salas',
                'Reservas',
                'Usuários',
                'Relatórios',
                'Hub Room',
                'Perfil',
                'Ajuda e suporte',
              ];
        for (final page in pages) {
          if (width < 1080) {
            await t.tap(find.byTooltip('Abrir menu'));
            await t.pumpAndSettle();
          }
          final target = width < 1080
              ? find
                    .descendant(
                      of: find.byType(Drawer),
                      matching: find.text(page),
                    )
                    .first
              : find.text(page).first;
          await t.ensureVisible(target);
          await t.tap(target);
          await t.pumpAndSettle();
          expect(t.takeException(), isNull, reason: page);
          expect(find.byType(Drawer).hitTestable(), findsNothing);
          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is SectionHeading &&
                  w.title ==
                      (page == 'Buscar salas'
                          ? 'Encontre seu espaço'
                          : page == 'Perfil'
                          ? 'Meu perfil'
                          : page),
            ),
            findsOneWidget,
          );
          if ([
            'Buscar salas',
            'Relatórios',
            'Perfil',
            'Hub Room',
          ].contains(page)) {
            await capture(
              t,
              key,
              '${role}_${width.toInt()}_${page.replaceAll(' ', '_')}',
            );
          }
        }
      });
    }
    testWidgets('Entrada em $width', (t) async {
      t.view.physicalSize = Size(width, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: const HubWork(initialData: {'user': null}),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await capture(t, key, 'entrada_${width.toInt()}');
    });
  }
  for (final width in [390.0, 1440.0]) {
    testWidgets('Telas principais respeitam texto ampliado em $width', (
      t,
    ) async {
      t.view.physicalSize = Size(width, 1000);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(HubWork(initialData: fixture('client')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.pumpWidget(
        const HubWork(key: ValueKey('auth'), initialData: {'user': null}),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
