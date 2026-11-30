import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'downloads.dart';
import 'photo_picker.dart';

import 'api.dart';
import 'design.dart';
import 'booking_flow.dart';
import 'report_widgets.dart';
import 'hub_room_connection.dart'
    if (dart.library.js_interop) 'hub_room_connection_web.dart';
import 'hub_room_panel.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Datas sempre em português, mesmo com o navegador em outro idioma.
  Intl.defaultLocale = 'pt_BR';
  await initializeDateFormatting('pt_BR');
  await initHubApi();
  runApp(const HubWork());
}

class HubWork extends StatelessWidget {
  final Map<String, dynamic>? initialData;
  const HubWork({super.key, this.initialData});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'HubWork Business Center',
    debugShowCheckedModeBanner: false,
    locale: const Locale('pt', 'BR'),
    supportedLocales: const [Locale('pt', 'BR')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: hubTheme(),
    home: HubShell(initialData: initialData),
  );
}

class HubShell extends StatefulWidget {
  final Map<String, dynamic>? initialData;
  const HubShell({super.key, this.initialData});
  @override
  State<HubShell> createState() => _HubShellState();
}

class _HubShellState extends State<HubShell> {
  final api = HubApi();
  late final HubRoomConnection hubRoom;
  Future<void> _iotWrites = Future<void>.value();
  HubRoomReading? _pendingReading;
  Timer? _iotRetry;
  bool iotSaving = false;
  String? iotSaveError;
  Map<String, dynamic> data = {};
  bool loading = true, busy = false;
  String page = 'Início',
      auth = 'welcome',
      query = '',
      category = 'Todas',
      failure = '';
  String roomStatus = 'Todas',
      roomSort = 'Nome',
      bookingFilter = 'Próximas',
      reportPeriod = 'Este mês',
      userQuery = '';
  int minCapacity = 0;
  DateTime? searchDate;
  final shellKey = GlobalKey<ScaffoldState>();
  final roomSearch = TextEditingController(),
      peopleSearch = TextEditingController();
  @override
  void dispose() {
    _iotRetry?.cancel();
    hubRoom.removeListener(_iotChanged);
    hubRoom.dispose();
    roomSearch.dispose();
    peopleSearch.dispose();
    super.dispose();
  }

  Map<String, dynamic>? get user => data['user'] as Map<String, dynamic>?;
  String get role => user?['role'] ?? 'client';
  List<Map<String, dynamic>> rows(String key) =>
      List<Map<String, dynamic>>.from(data[key] ?? []);
  List<Map<String, dynamic>> get rooms => rows('rooms');
  List<Map<String, dynamic>> get bookings => rows('bookings');
  String money(dynamic value) => NumberFormat.currency(
    locale: 'pt_BR',
    symbol: 'R\$',
  ).format((value as num? ?? 0) / 100);
  String when(String iso) => DateFormat(
    'dd/MM/yyyy · HH:mm',
    'pt_BR',
  ).format(DateTime.parse(iso).toUtc().subtract(const Duration(hours: 3)));
  List<String> get menu => role == 'admin'
      ? [
          'Dashboards',
          'Salas',
          'Reservas',
          'Usuários',
          'Relatórios',
          'Hub Room',
          'Perfil',
          'Ajuda e suporte',
        ]
      : role == 'professional'
      ? [
          'Início',
          'Minhas salas',
          'Agenda',
          'Ganhos',
          'Hub Room',
          'Perfil',
          'Ajuda e suporte',
        ]
      : [
          'Início',
          'Buscar salas',
          'Minhas reservas',
          'Histórico',
          'Favoritos',
          'Hub Room',
          'Perfil',
          'Ajuda e suporte',
        ];
  IconData navIcon(String name) => switch (name) {
    'Início' || 'Dashboards' => Icons.space_dashboard_outlined,
    'Salas' || 'Minhas salas' || 'Buscar salas' => Icons.meeting_room_outlined,
    'Reservas' ||
    'Minhas reservas' ||
    'Agenda' => Icons.calendar_today_outlined,
    'Histórico' => Icons.history,
    'Usuários' => Icons.people_outline,
    'Relatórios' || 'Ganhos' => Icons.bar_chart_rounded,
    'Favoritos' => Icons.favorite_border,
    'Hub Room' => Icons.sensors,
    'Perfil' => Icons.person_outline,
    _ => Icons.help_outline,
  };
  String get roleName => role == 'admin'
      ? 'Administrador'
      : role == 'professional'
      ? 'Profissional'
      : 'Cliente';
  void go(String value) {
    if (!menu.contains(value)) return;
    setState(() {
      page = value;
      if (['Minhas reservas', 'Reservas', 'Agenda'].contains(value)) {
        bookingFilter = 'Próximas';
      }
      if (value == 'Histórico') bookingFilter = 'Concluídas';
    });
    shellKey.currentState?.closeDrawer();
  }

  @override
  void initState() {
    super.initState();
    hubRoom = createHubRoomConnection(_receiveIot);
    hubRoom.addListener(_iotChanged);
    if (widget.initialData != null) {
      data = widget.initialData!;
      loading = false;
      if (role == 'admin') page = 'Dashboards';
    } else {
      refresh();
    }
  }

  void _iotChanged() {
    if (mounted) setState(() {});
  }

  void _syncIot() {
    if (widget.initialData != null) return;
    if (user != null && role == 'admin') {
      hubRoom.start();
    } else {
      _iotRetry?.cancel();
      _pendingReading = null;
      hubRoom.stop();
    }
  }

  void _receiveIot(HubRoomReading reading) {
    if (!mounted || role != 'admin' || user == null) return;
    _pendingReading = reading;
    _iotWrites = _iotWrites.then((_) => _saveIot(reading));
  }

  Future<void> _saveIot(HubRoomReading reading) async {
    if (!mounted || user == null || role != 'admin') return;
    setState(() {
      iotSaving = true;
      iotSaveError = null;
    });
    try {
      final result = await api.request({
        'action': 'iotReading',
        'topic': hubRoomTopic,
        'payload': reading.payload,
        'retained': reading.retained,
      });
      if (!mounted || user == null || role != 'admin') return;
      setState(() {
        data['iot'] = result['iot'];
        final config = result['iot'] as Map<String, dynamic>;
        final saved = config['reading'] as Map<String, dynamic>?;
        for (final room in rooms) {
          if (room['id'] == config['roomId'] && saved != null) {
            room['sensor'] = saved['state'];
            room['sensor_at'] = saved['receivedAt'];
          }
        }
        if (identical(_pendingReading, reading)) _pendingReading = null;
        iotSaving = false;
      });
    } catch (_) {
      if (!mounted || user == null || role != 'admin') return;
      setState(() {
        iotSaving = false;
        iotSaveError =
            'Leitura recebida, mas ainda não foi salva. Tentaremos novamente.';
      });
      _iotRetry?.cancel();
      _iotRetry = Timer(const Duration(seconds: 10), () {
        final pending = _pendingReading;
        if (pending != null) _receiveIot(pending);
      });
    }
  }

  Widget liveHubRoom() => HubRoomPanel(
    connection: hubRoom,
    config: Map<String, dynamic>.from(data['iot'] ?? {}),
    rooms: rooms,
    bookings: bookings,
    saving: iotSaving,
    saveError: iotSaveError,
    onReconnect: hubRoom.reconnect,
    onLink: (roomId) => act('iotConfig', {'roomId': roomId}),
  );

  Future<void> refresh() async {
    try {
      final result = await api.request();
      if (mounted) {
        setState(() {
          data = result;
          if (user != null && !menu.contains(page)) page = menu.first;
          loading = false;
          failure = '';
        });
        _syncIot();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          failure = clean(e);
          loading = false;
        });
        if (user != null) {
          toast('Não foi possível atualizar. Seus dados continuam visíveis.');
        }
      }
    }
  }

  String clean(Object e) => e.toString().replaceFirst('Exception: ', '');
  void toast(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
      );
    }
  }

  Future<bool> act(
    String action, [
    Map<String, dynamic> body = const {},
  ]) async {
    if (busy) return false;
    setState(() => busy = true);
    try {
      final result = await api.request({'action': action, ...body});
      if (mounted) {
        setState(() {
          if (result.containsKey('user')) {
            data = result;
            if (action == 'login' || action == 'register') page = menu.first;
          }
          busy = false;
        });
        _syncIot();
      }
      if (result['message'] != null) toast(result['message']);
      return true;
    } catch (e) {
      if (mounted) setState(() => busy = false);
      toast(clean(e));
      return false;
    }
  }

  Widget title(String text, {String? sub, Widget? trailing}) =>
      SectionHeading(text, subtitle: sub, action: trailing);
  Widget box(Widget child, {EdgeInsets padding = const EdgeInsets.all(24)}) =>
      HubPanel(padding: padding, child: child);
  Widget empty(String message) => EmptyPanel(message);

  Widget button(
    String label,
    VoidCallback fn, {
    IconData? icon,
  }) => FilledButton(
    onPressed: busy ? null : fn,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 8)],
        Flexible(child: Text(label, textAlign: TextAlign.center)),
      ],
    ),
  );
  Widget logo({bool light = false}) => Image.asset(
    'assets/logo-full.png',
    width: 164,
    height: 58,
    fit: BoxFit.contain,
  );

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              logo(),
              const SizedBox(height: 28),
              const SizedBox(
                width: 180,
                child: LinearProgressIndicator(minHeight: 3),
              ),
              const SizedBox(height: 18),
              const Text(
                'Preparando seu espaço…',
                style: TextStyle(color: muted),
              ),
            ],
          ),
        ),
      );
    }
    if (failure.isNotEmpty && user == null) {
      return Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: EmptyPanel(
                'Não foi possível conectar',
                detail: failure,
                icon: Icons.wifi_off_rounded,
                action: button('Tentar novamente', refresh),
              ),
            ),
          ),
        ),
      );
    }
    if (user == null) return authScreen();
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 1080;
        final shortcuts = role == 'client'
            ? ['Início', 'Buscar salas', 'Minhas reservas']
            : role == 'professional'
            ? ['Início', 'Minhas salas', 'Agenda']
            : ['Dashboards', 'Salas', 'Reservas'];
        final nav = Material(
          color: navy,
          child: SafeArea(
            child: SizedBox(
              width: 256,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 28, 24, 26),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          padding: const EdgeInsets.all(4),
                          child: Image.asset(
                            'assets/logo-mark.png',
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'HubWork',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 25,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                  letterSpacing: -.6,
                                ),
                              ),
                              Text(
                                'BUSINESS CENTER',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: mint,
                                  letterSpacing: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Text(
                      role == 'admin'
                          ? 'GESTÃO DO CENTRO'
                          : role == 'professional'
                          ? 'SEUS ESPAÇOS'
                          : 'ÁREA DO CLIENTE',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xff8da6b4),
                        letterSpacing: 1.6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        for (final item in menu)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 5),
                            child: Material(
                              color: page == item
                                  ? const Color(0xff214b59)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => go(item),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 14,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        navIcon(item),
                                        size: 21,
                                        color: page == item
                                            ? mint
                                            : const Color(0xffa4bcc7),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          item,
                                          style: TextStyle(
                                            fontSize: 15,
                                            color: page == item
                                                ? Colors.white
                                                : const Color(0xffb8cbd4),
                                            fontWeight: page == item
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.all(20),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xff173b4b),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xff2b4d5d)),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.sensors, color: mint, size: 22),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Hub Room',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'Ocupação dos espaços',
                                style: TextStyle(
                                  color: Color(0xff9db4bf),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: () => confirm(
                      'Sair da conta?',
                      'Você pode entrar novamente quando quiser.',
                      () => act('logout'),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.fromLTRB(30, 4, 24, 24),
                      child: Row(
                        children: [
                          Icon(
                            Icons.logout,
                            color: Color(0xffa4bcc7),
                            size: 19,
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Sair da conta',
                              style: TextStyle(
                                color: Color(0xffb8cbd4),
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        final unread = rows('notices').where((n) => n['read'] != 1).length;
        final top = Container(
          height: 80,
          padding: EdgeInsets.symmetric(horizontal: wide ? 32 : 16),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(bottom: BorderSide(color: line)),
          ),
          child: Row(
            children: [
              if (!wide)
                IconButton(
                  tooltip: 'Abrir menu',
                  onPressed: () => shellKey.currentState?.openDrawer(),
                  icon: const Icon(Icons.menu_rounded),
                ),
              if (wide)
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          roleName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, color: muted),
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10),
                        child: Icon(
                          Icons.chevron_right,
                          size: 16,
                          color: muted,
                        ),
                      ),
                      Flexible(
                        child: Text(
                          page,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                const Expanded(
                  child: Text(
                    'HubWork',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 23, fontWeight: FontWeight.w600),
                  ),
                ),
              if (wide)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: canvas,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    DateFormat('d MMM, yyyy', 'pt_BR').format(DateTime.now()),
                    style: const TextStyle(fontSize: 13, color: muted),
                  ),
                ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Atualizar dados',
                onPressed: busy ? null : refresh,
                icon: const Icon(Icons.refresh_rounded, size: 21, color: muted),
              ),
              IconButton(
                tooltip: 'Notificações',
                onPressed: notices,
                icon: Badge(
                  isLabelVisible: unread > 0,
                  label: Text('$unread'),
                  child: const Icon(
                    Icons.notifications_none_rounded,
                    size: 23,
                    color: navy,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () => go('Perfil'),
                child: Row(
                  children: [
                    userAvatar(
                      user!,
                      19,
                      const TextStyle(color: teal, fontWeight: FontWeight.w600),
                    ),
                    if (wide) ...[
                      const SizedBox(width: 10),
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 160,
                            child: Text(
                              user!['name'],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          Text(
                            roleName,
                            style: const TextStyle(fontSize: 12, color: muted),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
        return Scaffold(
          key: shellKey,
          drawer: wide ? null : Drawer(width: 280, child: nav),
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  height: 72,
                  selectedIndex: shortcuts.contains(page)
                      ? shortcuts.indexOf(page)
                      : 3,
                  onDestinationSelected: (i) {
                    if (i == 3) {
                      shellKey.currentState?.openDrawer();
                    } else {
                      go(shortcuts[i]);
                    }
                  },
                  destinations: [
                    for (final item in shortcuts)
                      NavigationDestination(
                        icon: Icon(navIcon(item)),
                        label: item == 'Buscar salas'
                            ? 'Salas'
                            : item == 'Minhas reservas'
                            ? 'Reservas'
                            : item == 'Minhas salas'
                            ? 'Salas'
                            : item,
                      ),
                    const NavigationDestination(
                      icon: Icon(Icons.grid_view_rounded),
                      label: 'Mais',
                    ),
                  ],
                ),
          body: Row(
            children: [
              if (wide) nav,
              Expanded(
                child: Column(
                  children: [
                    top,
                    if (busy) const LinearProgressIndicator(minHeight: 2),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: refresh,
                        child: SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.all(wide ? 32 : 20),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 1380),
                              child: content(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget authPhotoPanel() => LayoutBuilder(
    builder: (context, hero) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: hero.maxHeight),
        child: Padding(
          padding: const EdgeInsets.all(48),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 9,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset(
                      'assets/logo-mark.png',
                      width: 30,
                      height: 30,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 10),
                    const Flexible(
                      child: Text(
                        'HubWork',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'O espaço certo.\nNo seu tempo.',
                      style: TextStyle(
                        fontSize: 56,
                        height: 1.1,
                        color: Colors.white,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -1.5,
                      ),
                    ),
                    const SizedBox(height: 20),
                    const SizedBox(
                      width: 420,
                      child: Text(
                        'Salas para trabalhar, atender e reunir.\nEscolha seu espaço e organize sua rotina.',
                        style: TextStyle(
                          fontSize: 19,
                          color: Color(0xffd3e1e6),
                          height: 1.6,
                        ),
                      ),
                    ),
                    const SizedBox(height: 32),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final item in [
                          {
                            'icon': Icons.meeting_room_outlined,
                            'text': 'Espaços equipados',
                          },
                          {
                            'icon': Icons.calendar_month_outlined,
                            'text': 'Reserva por hora',
                          },
                        ])
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: .1),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: .2),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  item['icon'] as IconData,
                                  size: 19,
                                  color: mint,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    item['text'] as String,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 32),
                    const Text(
                      'Espaços inteligentes. Resultados reais.',
                      style: TextStyle(fontSize: 13, color: Color(0xff9fb9c5)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  Widget authScreen() => LayoutBuilder(
    builder: (context, c) {
      final wide = c.maxWidth >= 950;
      return Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [canvas, Color(0xffe3f1f0)],
            ),
          ),
          child: SafeArea(
            child: Row(
              children: [
                if (wide)
                  Expanded(
                    flex: 6,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(26),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.asset(
                              'assets/estudio.jpeg',
                              fit: BoxFit.cover,
                              alignment: const Alignment(0, -.2),
                            ),
                            Container(
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0x33102d3c),
                                    Color(0xee102d3c),
                                  ],
                                ),
                              ),
                            ),
                            authPhotoPanel(),
                          ],
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  flex: 5,
                  child: Center(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.all(wide ? 40 : 20),
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 460),
                        padding: EdgeInsets.symmetric(
                          horizontal: wide ? 40 : 24,
                          vertical: wide ? 40 : 28,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(color: line),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x14102d3c),
                              blurRadius: 40,
                              offset: Offset(0, 16),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Align(
                              alignment: Alignment.center,
                              child: Image.asset(
                                'assets/logo-full.png',
                                width: 170,
                                height: 94,
                                fit: BoxFit.contain,
                              ),
                            ),
                            const SizedBox(height: 26),
                            if (auth == 'welcome')
                              welcome()
                            else
                              AuthForm(
                                key: ValueKey(auth),
                                mode: auth,
                                busy: busy,
                                onMode: (v) => setState(() => auth = v),
                                onSubmit: (action, body) async {
                                  final ok = await act(action, body);
                                  if (ok && action != 'recover') {
                                    setState(() => page = menu.first);
                                  }
                                  return ok;
                                },
                              ),
                            const SizedBox(height: 26),
                            const Divider(),
                            const SizedBox(height: 18),
                            const Text(
                              'HubWork Business Center · Caçapava, SP',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12, color: muted),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  Widget welcome() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'BEM-VINDO AO SEU ESPAÇO',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12,
          color: teal,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.4,
        ),
      ),
      const SizedBox(height: 12),
      const Text(
        'Bem-vindo ao HubWork',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 34,
          fontWeight: FontWeight.w600,
          letterSpacing: -.8,
          height: 1.2,
        ),
      ),
      const SizedBox(height: 16),
      const Text(
        'Encontre sua próxima sala e mantenha cada reserva sob controle.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 17, color: muted, height: 1.6),
      ),
      const SizedBox(height: 30),
      button('Entrar na minha conta', () => setState(() => auth = 'login')),
      const SizedBox(height: 12),
      OutlinedButton(
        onPressed: () => setState(() => auth = 'register'),
        child: const Text('Criar uma conta'),
      ),
      const SizedBox(height: 28),
      const HubPanel(
        padding: EdgeInsets.all(18),
        color: canvas,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.verified_user_outlined, size: 22, color: teal),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Um lugar para cada necessidade.',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Salas executivas, consultórios, reuniões e estúdios.',
                    style: TextStyle(fontSize: 14, color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget content() {
    if (!menu.contains(page)) return home();
    switch (page) {
      case 'Dashboards':
        return role == 'admin' ? adminDashboards() : home();
      case 'Início':
        return home();
      case 'Buscar salas':
      case 'Salas':
      case 'Minhas salas':
      case 'Favoritos':
        return roomList();
      case 'Minhas reservas':
      case 'Reservas':
      case 'Agenda':
      case 'Histórico':
        return reservationList();
      case 'Usuários':
        return usersView();
      case 'Relatórios':
      case 'Ganhos':
        return reports();
      case 'Hub Room':
        return sensors();
      case 'Perfil':
        return profile();
      case 'Ajuda e suporte':
        return support();
      default:
        return home();
    }
  }

  Widget adminDashboards() {
    final now = DateTime.now().toUtc();
    final day = now.subtract(const Duration(hours: 3));
    final start = DateTime.utc(day.year, day.month, day.day, 3);
    final end = start.add(const Duration(days: 1));
    final today = bookings
        .where(
          (b) =>
              b['status'] == 'confirmed' &&
              DateTime.parse(b['start']).isBefore(end) &&
              DateTime.parse(b['end']).isAfter(start),
        )
        .toList();
    final upcoming =
        bookings
            .where(
              (b) =>
                  b['status'] == 'confirmed' &&
                  DateTime.parse(b['end']).isAfter(now),
            )
            .toList()
          ..sort((a, b) => a['start'].compareTo(b['start']));
    final occupied = rooms.where((r) => r['sensor'] == 'occupied').length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          'Dashboards',
          eyebrow: 'ADMINISTRAÇÃO',
          subtitle: 'Visão geral do HubWork Business Center.',
          action: button(
            'Ver relatórios',
            () => go('Relatórios'),
            icon: Icons.bar_chart_rounded,
          ),
        ),
        statGrid([
          StatCard(
            label: 'Salas disponíveis',
            value: '${rooms.where((r) => r['status'] == 'available').length}',
            icon: Icons.meeting_room_outlined,
            note: '${rooms.length} salas cadastradas',
          ),
          StatCard(
            label: 'Reservas de hoje',
            value: '${today.length}',
            icon: Icons.calendar_today_outlined,
            note: 'Confirmadas para o dia',
          ),
          StatCard(
            label: 'Usuários ativos',
            value: '${rows('users').where((u) => u['active'] == 1).length}',
            icon: Icons.people_outline,
            note: 'Clientes, profissionais e administrador',
          ),
        ]),
        const SizedBox(height: 28),
        liveHubRoom(),
        const SizedBox(height: 28),
        ResponsiveColumns(
          main: WeekUsage(bookings: bookings),
          aside: HubPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Gestão do centro',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 14),
                for (final item in [
                  'Salas',
                  'Reservas',
                  'Usuários',
                  'Hub Room',
                ])
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(navIcon(item), color: teal),
                    title: Text(item),
                    onTap: () => go(item),
                  ),
                const Divider(),
                Text(
                  '$occupied salas com check-in no último estado recebido',
                  style: const TextStyle(fontSize: 14),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Confira a origem e o horário da leitura no Hub Room.',
                  style: TextStyle(color: muted, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 28),
        const Text(
          'Próximas reservas do centro',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 14),
        if (upcoming.isEmpty)
          const EmptyPanel(
            'Nenhuma reserva futura.',
            detail: 'As reservas confirmadas aparecerão aqui.',
            icon: Icons.event_available_outlined,
          )
        else
          ...upcoming.take(3).map(bookingCard),
      ],
    );
  }

  /// Faixa de boas-vindas com foto, no topo do Início.
  Widget homeBanner({
    required String greeting,
    required String eyebrow,
    required String subtitle,
    required Widget action,
  }) => ClipRRect(
    borderRadius: BorderRadius.circular(24),
    child: Stack(
      children: [
        Positioned.fill(
          child: Image.asset(
            'assets/coworking.jpeg',
            fit: BoxFit.cover,
            errorBuilder: (c, e, s) => const ColoredBox(color: navy),
          ),
        ),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Color(0xf2102d3c),
                  Color(0xb3102d3c),
                  Color(0x4d102d3c),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 30, 32, 30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                eyebrow,
                style: const TextStyle(
                  fontSize: 12,
                  color: mint,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.4,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                greeting,
                style: const TextStyle(
                  fontSize: 34,
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -.8,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: const TextStyle(fontSize: 16, color: Color(0xffd3e1e6)),
              ),
              const SizedBox(height: 22),
              action,
            ],
          ),
        ),
      ],
    ),
  );

  Widget home() {
    final owned = rooms
        .where((r) => role != 'professional' || r['owner_id'] == user!['id'])
        .toList();
    final upcoming =
        bookings
            .where(
              (b) =>
                  b['status'] == 'confirmed' &&
                  DateTime.parse(b['end']).isAfter(DateTime.now()),
            )
            .toList()
          ..sort((a, b) => a['start'].compareTo(b['start']));
    final predicted = upcoming.fold<num>(0, (v, b) => v + (b['total'] as num));
    final isClient = role == 'client';
    final primary = isClient
        ? 'Buscar salas'
        : role == 'admin'
        ? 'Salas'
        : 'Minhas salas';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        homeBanner(
          greeting: 'Olá, ${user!['name'].toString().split(' ').first}!',
          eyebrow: isClient ? 'SEU DIA, SEU ESPAÇO' : 'VISÃO GERAL',
          subtitle: isClient
              ? 'Tudo pronto para o seu próximo compromisso?'
              : 'Acompanhe salas, reservas e disponibilidade.',
          action: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: navy,
            ),
            onPressed: () => go(primary),
            icon: Icon(
              isClient ? Icons.search : Icons.meeting_room_outlined,
              size: 18,
            ),
            label: Text(isClient ? 'Encontrar uma sala' : 'Gerenciar salas'),
          ),
        ),
        const SizedBox(height: 24),
        statGrid([
          StatCard(
            label: isClient ? 'Salas disponíveis' : 'Salas cadastradas',
            value:
                (isClient
                        ? owned.where((r) => r['status'] == 'available').length
                        : owned.length)
                    .toString(),
            icon: Icons.meeting_room_outlined,
            note: isClient
                ? 'Prontas para novas reservas'
                : '${owned.where((r) => r['status'] == 'maintenance').length} em manutenção',
          ),
          StatCard(
            label: 'Próximas reservas',
            value: upcoming.length.toString(),
            icon: Icons.calendar_month_outlined,
            note: 'Confirmadas e ainda não concluídas',
          ),
          StatCard(
            label: isClient ? 'Seus favoritos' : 'Valor previsto',
            value: isClient
                ? (data['favorites'] as List? ?? []).length.toString()
                : money(predicted),
            icon: isClient
                ? Icons.favorite_border
                : Icons.account_balance_wallet_outlined,
            note: isClient
                ? 'Seus espaços preferidos'
                : 'Reservas futuras · sem baixa de pagamento',
          ),
        ]),
        const SizedBox(height: 28),
        ResponsiveColumns(
          main: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Sua próxima reserva',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => go(
                      isClient
                          ? 'Minhas reservas'
                          : role == 'admin'
                          ? 'Reservas'
                          : 'Agenda',
                    ),
                    child: const Text('Ver agenda'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (upcoming.isEmpty)
                EmptyPanel(
                  'Sua agenda está livre',
                  detail: isClient
                      ? 'Escolha uma sala e reserve o melhor horário para você.'
                      : 'As próximas reservas aparecerão aqui.',
                  icon: Icons.event_available_outlined,
                  action: isClient
                      ? button('Explorar salas', () => go('Buscar salas'))
                      : null,
                )
              else
                bookingCard(upcoming.first, featured: true),
            ],
          ),
          aside: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: navy,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.sensors, color: mint, size: 23),
                    SizedBox(width: 10),
                    Text(
                      'Hub Room',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w500,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const Text(
                  'Presença e reserva.\nCada informação no seu lugar.',
                  style: TextStyle(
                    fontSize: 22,
                    height: 1.25,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '${owned.where((r) => r['sensor'] != 'offline').length} de ${owned.length} salas com uma leitura registrada.',
                  style: const TextStyle(
                    color: Color(0xffb3c9d3),
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 20),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: mint,
                    side: const BorderSide(color: Color(0xff476573)),
                  ),
                  onPressed: () => go('Hub Room'),
                  child: const Text('Consultar ocupação'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 28),
        Row(
          children: [
            Expanded(
              child: Text(
                isClient ? 'Encontre seu próximo espaço' : 'Seus espaços',
                style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              onPressed: () => go(primary),
              child: const Text('Ver todos'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          isClient
              ? 'Estrutura para transformar seu dia de trabalho.'
              : 'Uma visão rápida da disponibilidade de cada sala.',
          style: const TextStyle(fontSize: 15, color: muted),
        ),
        const SizedBox(height: 20),
        if (owned.isEmpty)
          EmptyPanel(
            'Você ainda não tem salas cadastradas.',
            action: button('Cadastrar primeira sala', () => roomEditor(null)),
          )
        else
          grid(owned.take(isClient ? 3 : 4).map(roomCard).toList()),
      ],
    );
  }

  Widget statGrid(List<Widget> children) => LayoutBuilder(
    builder: (ctx, c) {
      if (c.maxWidth < 540) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  SizedBox(width: 220, child: children[i]),
                  if (i < children.length - 1) const SizedBox(width: 12),
                ],
              ],
            ),
          ),
        );
      }
      final count = c.maxWidth >= 800 ? children.length : 2;
      return Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [
          for (final child in children)
            SizedBox(
              width: (c.maxWidth - (count - 1) * 16) / count,
              child: child,
            ),
        ],
      );
    },
  );
  Widget metric(String name, String value, IconData icon, double width) =>
      SizedBox(
        width: width > 720 ? (width - 32) / 3 : width,
        child: StatCard(label: name, value: value, icon: icon),
      );
  Widget grid(List<Widget> children) => LayoutBuilder(
    builder: (ctx, c) {
      final count = c.maxWidth >= 1120
          ? 3
          : c.maxWidth >= 650
          ? 2
          : 1;
      return Wrap(
        spacing: 20,
        runSpacing: 20,
        children: [
          for (final child in children)
            SizedBox(
              width: (c.maxWidth - (count - 1) * 20) / count,
              child: child,
            ),
        ],
      );
    },
  );

  Widget status(String label, Color color) => StatusPill(label, color: color);
  Widget photo(Map r, {double height = 200}) => Image.asset(
    'assets/${r['image'].toString().split('/').last}',
    height: height,
    width: double.infinity,
    fit: BoxFit.cover,
    errorBuilder: (c, e, s) => Container(
      height: height,
      color: pale,
      child: const Center(
        child: Icon(Icons.meeting_room, size: 40, color: teal),
      ),
    ),
  );
  String roomLabel(Map r) => r['status'] == 'available'
      ? 'Disponível'
      : r['status'] == 'maintenance'
      ? 'Em manutenção'
      : 'Indisponível';
  Color roomColor(Map r) => r['status'] == 'available'
      ? teal
      : r['status'] == 'maintenance'
      ? const Color(0xffa96b10)
      : muted;
  static const _amenityIcons = {
    'Wi-fi': Icons.wifi,
    'Ar-condicionado': Icons.ac_unit_outlined,
    'TV': Icons.tv_outlined,
    'Café': Icons.coffee_outlined,
  };

  List<String> amenities(Map r) {
    try {
      return List<String>.from(jsonDecode(r['amenities'] ?? '[]'));
    } catch (_) {
      return const [];
    }
  }

  Widget roomCard(Map<String, dynamic> r) {
    final fav = (data['favorites'] as List? ?? []).contains(r['id']);
    final canEdit =
        role == 'admin' ||
        (role == 'professional' && r['owner_id'] == user!['id']);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => detail(r),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                photo(r, height: 210),
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const [.55, 1],
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: .45),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 14,
                  left: 14,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      r['category'],
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 10,
                  right: 10,
                  child: Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    child: IconButton(
                      tooltip: fav ? 'Remover dos favoritos' : 'Favoritar',
                      onPressed: busy
                          ? null
                          : () => act('favorite', {
                              'roomId': r['id'],
                              'value': !fav,
                            }),
                      icon: Icon(
                        fav
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        color: teal,
                        size: 20,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 14,
                  bottom: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.circle, size: 8, color: roomColor(r)),
                        const SizedBox(width: 6),
                        Text(
                          roomLabel(r),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: roomColor(r),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r['name'],
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -.3,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        size: 16,
                        color: muted,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          r['location'],
                          style: const TextStyle(fontSize: 14, color: muted),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _amenity(
                        '${r['capacity']} pessoas',
                        Icons.people_outline,
                      ),
                      for (final a in amenities(r))
                        _amenity(a, _amenityIcons[a] ?? Icons.check),
                    ],
                  ),
                ],
              ),
            ),
            Container(
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              decoration: BoxDecoration(
                color: canvas,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Preço por hora',
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                      Text(
                        money(r['price']),
                        style: const TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.w700,
                          color: teal,
                          letterSpacing: -.6,
                          height: 1.15,
                        ),
                      ),
                    ],
                  ),
                  FilledButton(
                    onPressed: () => detail(r),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Ver detalhes'),
                        SizedBox(width: 6),
                        Icon(Icons.arrow_forward_rounded, size: 18),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (canEdit)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                child: Wrap(
                  spacing: 8,
                  children: [
                    TextButton.icon(
                      onPressed: () => roomEditor(r),
                      icon: const Icon(Icons.edit_outlined, size: 17),
                      label: const Text('Editar'),
                    ),
                    TextButton(
                      onPressed: () => confirm(
                        'Arquivar sala?',
                        'Salas com reservas futuras não podem ser arquivadas.',
                        () => act('archiveRoom', {'id': r['id']}),
                      ),
                      child: const Text(
                        'Arquivar',
                        style: TextStyle(color: muted),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _amenity(String label, IconData icon) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: pale,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: teal),
        const SizedBox(width: 5),
        Flexible(
          child: Text(label, style: const TextStyle(color: navy, fontSize: 13)),
        ),
      ],
    ),
  );

  Future<void> pickSearchDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = await showDatePicker(
      context: context,
      initialDate: searchDate ?? today.add(const Duration(days: 1)),
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
      helpText: 'Para quando é a reserva?',
    );
    if (d != null && mounted) setState(() => searchDate = d);
  }

  Widget _searchField({
    required IconData icon,
    required String label,
    required Widget child,
  }) => Container(
    constraints: const BoxConstraints(minHeight: 64),
    padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        Icon(icon, color: teal, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: muted,
                  fontWeight: FontWeight.w600,
                  letterSpacing: .3,
                ),
              ),
              child,
            ],
          ),
        ),
      ],
    ),
  );

  /// Barra de busca no estilo dos sites de viagem: o quê, quando e quantas pessoas.
  Widget searchBar() {
    final what = _searchField(
      icon: Icons.search_rounded,
      label: 'SALA OU LOCAL',
      child: TextField(
        controller: roomSearch,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
        decoration: const InputDecoration(
          hintText: 'Buscar por nome ou localização',
          isDense: true,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: EdgeInsets.symmetric(vertical: 6),
        ),
        onChanged: (v) => setState(() => query = v),
      ),
    );
    final when = InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: pickSearchDate,
      child: _searchField(
        icon: Icons.calendar_month_outlined,
        label: 'DATA',
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  searchDate == null
                      ? 'Qualquer data'
                      : DateFormat(
                          "EEE, dd 'de' MMM",
                          'pt_BR',
                        ).format(searchDate!),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (searchDate != null)
                InkWell(
                  onTap: () => setState(() => searchDate = null),
                  child: const Icon(Icons.close, size: 18, color: muted),
                ),
            ],
          ),
        ),
      ),
    );
    final people = _searchField(
      icon: Icons.people_outline,
      label: 'PESSOAS',
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: minCapacity,
          isExpanded: true,
          isDense: true,
          style: const TextStyle(
            fontFamily: 'Jost',
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: navy,
          ),
          items: const [
            DropdownMenuItem(value: 0, child: Text('Qualquer capacidade')),
            DropdownMenuItem(value: 2, child: Text('2 ou mais')),
            DropdownMenuItem(value: 4, child: Text('4 ou mais')),
            DropdownMenuItem(value: 6, child: Text('6 ou mais')),
            DropdownMenuItem(value: 10, child: Text('10 ou mais')),
          ],
          onChanged: (v) => setState(() => minCapacity = v!),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [navy, Color(0xff0d4a57)]),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Para quando e para quantas pessoas?',
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (ctx, c) => c.maxWidth >= 760
                ? IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 5, child: what),
                        const SizedBox(width: 10),
                        Expanded(flex: 3, child: when),
                        const SizedBox(width: 10),
                        Expanded(flex: 3, child: people),
                      ],
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      what,
                      const SizedBox(height: 10),
                      when,
                      const SizedBox(height: 10),
                      people,
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget roomList() {
    var filtered = rooms
        .where(
          (r) =>
              (role != 'professional' || r['owner_id'] == user!['id']) &&
              (page != 'Favoritos' ||
                  (data['favorites'] as List).contains(r['id'])) &&
              (category == 'Todas' || r['category'] == category) &&
              (roomStatus == 'Todas' || r['status'] == roomStatus) &&
              ((r['capacity'] as num) >= minCapacity) &&
              ('${r['name']} ${r['location']}'.toLowerCase().contains(
                query.toLowerCase(),
              )),
        )
        .toList();
    filtered.sort(
      (a, b) => roomSort == 'Menor preço'
          ? (a['price'] as num).compareTo(b['price'] as num)
          : roomSort == 'Maior capacidade'
          ? (b['capacity'] as num).compareTo(a['capacity'] as num)
          : a['name'].compareTo(b['name']),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          page == 'Buscar salas' ? 'Encontre seu espaço' : page,
          eyebrow: page == 'Favoritos' ? 'SALVOS POR VOCÊ' : 'ESPAÇOS HUBWORK',
          subtitle: page == 'Favoritos'
              ? 'Suas salas preferidas, sempre por perto.'
              : 'Escolha a estrutura ideal para o seu próximo compromisso.',
          action: role == 'client'
              ? null
              : button('Nova sala', () => roomEditor(null), icon: Icons.add),
        ),
        searchBar(),
        const SizedBox(height: 16),
        box(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final v in [
                    'Todas',
                    'Executiva',
                    'Consultório',
                    'Reunião',
                    'Estúdio',
                  ])
                    ChoiceChip(
                      label: Text(v),
                      selected: category == v,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => category = v),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              LayoutBuilder(
                builder: (ctx, c) {
                  final w = c.maxWidth >= 700
                      ? (c.maxWidth - 12) / 2
                      : c.maxWidth;
                  final fields = Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      SizedBox(
                        width: w,
                        child: DropdownButtonFormField<String>(
                          key: ValueKey(roomStatus),
                          initialValue: roomStatus,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Disponibilidade',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'Todas',
                              child: Text('Todas as salas'),
                            ),
                            DropdownMenuItem(
                              value: 'available',
                              child: Text('Disponíveis'),
                            ),
                            DropdownMenuItem(
                              value: 'maintenance',
                              child: Text('Em manutenção'),
                            ),
                            DropdownMenuItem(
                              value: 'inactive',
                              child: Text('Indisponíveis'),
                            ),
                          ],
                          onChanged: (v) => setState(() => roomStatus = v!),
                        ),
                      ),
                      SizedBox(
                        width: w,
                        child: DropdownButtonFormField<String>(
                          key: ValueKey(roomSort),
                          initialValue: roomSort,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Ordenar por',
                          ),
                          items: ['Nome', 'Menor preço', 'Maior capacidade']
                              .map(
                                (v) =>
                                    DropdownMenuItem(value: v, child: Text(v)),
                              )
                              .toList(),
                          onChanged: (v) => setState(() => roomSort = v!),
                        ),
                      ),
                    ],
                  );
                  return c.maxWidth < 700
                      ? ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          childrenPadding: const EdgeInsets.only(top: 12),
                          leading: const Icon(Icons.tune, size: 20),
                          title: const Text(
                            'Mais filtros',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          children: [fields],
                        )
                      : fields;
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Text(
          '${filtered.length} ${filtered.length == 1 ? 'espaço encontrado' : 'espaços encontrados'}'
          '${searchDate == null ? '' : ' · reserva para ${DateFormat("dd/MM", 'pt_BR').format(searchDate!)}'}',
          style: const TextStyle(color: muted, fontSize: 14),
        ),
        const SizedBox(height: 16),
        if (filtered.isEmpty)
          EmptyPanel(
            'Nenhuma sala encontrada.',
            detail:
                'Experimente outra categoria, capacidade ou disponibilidade.',
            icon: Icons.search_off_rounded,
            action: TextButton(
              onPressed: () => setState(() {
                query = '';
                roomSearch.clear();
                category = 'Todas';
                roomStatus = 'Todas';
                minCapacity = 0;
                searchDate = null;
              }),
              child: const Text('Limpar filtros'),
            ),
          )
        else
          grid(filtered.map(roomCard).toList()),
      ],
    );
  }

  void detail(Map<String, dynamic> r) => showDialog(
    context: context,
    builder: (ctx) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 850),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                children: [
                  photo(r, height: 280),
                  Positioned(
                    top: 14,
                    right: 14,
                    child: Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      child: IconButton(
                        tooltip: 'Fechar detalhes',
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close, size: 21),
                      ),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        status(r['category'], teal),
                        status(roomLabel(r), roomColor(r)),
                      ],
                    ),
                    const SizedBox(height: 18),
                    SectionHeading(r['name'], subtitle: r['location']),
                    ResponsiveColumns(
                      breakpoint: 650,
                      asideWidth: 250,
                      main: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r['description'],
                            style: const TextStyle(fontSize: 16, height: 1.6),
                          ),
                          const SizedBox(height: 24),
                          const Text(
                            'O que este espaço oferece',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 14,
                            runSpacing: 12,
                            children: [
                              _amenity(
                                '${r['capacity']} pessoas',
                                Icons.people_outline,
                              ),
                              for (final a in List<String>.from(
                                jsonDecode(r['amenities']),
                              ))
                                _amenity(
                                  a,
                                  {
                                        'Wi-fi': Icons.wifi,
                                        'TV': Icons.tv_outlined,
                                        'Café': Icons.coffee_outlined,
                                        'Ar-condicionado': Icons.ac_unit,
                                      }[a] ??
                                      Icons.check,
                                ),
                            ],
                          ),
                          const SizedBox(height: 22),
                          const Text(
                            'Funcionamento das 08h às 20h.\nTodos os horários seguem o fuso de São Paulo.',
                            style: TextStyle(fontSize: 14, color: muted),
                          ),
                        ],
                      ),
                      aside: HubPanel(
                        color: canvas,
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Por hora',
                              style: TextStyle(fontSize: 14, color: muted),
                            ),
                            Text(
                              money(r['price']),
                              style: const TextStyle(
                                fontSize: 34,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -1,
                              ),
                            ),
                            const SizedBox(height: 18),
                            FilledButton(
                              onPressed: r['status'] == 'available'
                                  ? () {
                                      Navigator.pop(ctx);
                                      bookingEditor(r);
                                    }
                                  : null,
                              child: const Text('Reservar sala'),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Confira os horários disponíveis na próxima etapa.',
                              style: TextStyle(fontSize: 13, color: muted),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Future<void> confirm(
    String heading,
    String message,
    Future<bool> Function() fn,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(heading),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
    if (ok == true && await fn()) toast('Tudo certo! Alteração concluída.');
  }

  void bookingEditor(Map<String, dynamic> r) {
    showDialog(
      context: context,
      builder: (ctx) => BookingFlow(
        initialDate: searchDate,
        room: r,
        loadSlots: (date) async {
          if (widget.initialData != null) {
            return bookings
                .where(
                  (b) => b['room_id'] == r['id'] && b['status'] == 'confirmed',
                )
                .map((b) => {'start': b['start'], 'end': b['end']})
                .toList();
          }
          final result = await api.request({
            'action': 'availability',
            'roomId': r['id'],
            'date': DateFormat('yyyy-MM-dd').format(date),
          });
          return List<Map<String, dynamic>>.from(result['slots'] ?? []);
        },
        onConfirm: (body) async =>
            await act('book', body) ? '${data['createdBooking'] ?? ''}' : null,
        onSuccess: () {
          Navigator.pop(ctx);
          go(
            role == 'client'
                ? 'Minhas reservas'
                : role == 'admin'
                ? 'Reservas'
                : 'Agenda',
          );
          toast('Reserva confirmada. Seu espaço já está na agenda!');
        },
      ),
    );
  }

  String bookingLabel(Map b) {
    if (b['status'] == 'cancelled') return 'Cancelada';
    if (DateTime.parse(b['end']).isBefore(DateTime.now())) return 'Concluída';
    if (DateTime.parse(b['start']).isBefore(DateTime.now())) {
      return 'Em andamento';
    }
    return 'Confirmada';
  }

  Widget reservationList() {
    final now = DateTime.now();
    final list = bookings
        .where(
          (b) => bookingFilter == 'Todas'
              ? true
              : bookingFilter == 'Canceladas'
              ? b['status'] == 'cancelled'
              : bookingFilter == 'Concluídas'
              ? b['status'] == 'confirmed' &&
                    DateTime.parse(b['end']).isBefore(now)
              : b['status'] == 'confirmed' &&
                    DateTime.parse(b['end']).isAfter(now),
        )
        .toList();
    list.sort(
      (a, b) => bookingFilter == 'Próximas'
          ? a['start'].compareTo(b['start'])
          : b['start'].compareTo(a['start']),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          page,
          eyebrow: 'SUA AGENDA',
          subtitle: 'Cada compromisso organizado, do início ao fim.',
          action: role == 'client'
              ? button(
                  'Nova reserva',
                  () => go('Buscar salas'),
                  icon: Icons.add,
                )
              : null,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final v in ['Próximas', 'Concluídas', 'Canceladas', 'Todas'])
              ChoiceChip(
                label: Text(v),
                selected: bookingFilter == v,
                showCheckmark: false,
                onSelected: (_) => setState(() => bookingFilter = v),
              ),
          ],
        ),
        const SizedBox(height: 24),
        if (list.isEmpty)
          EmptyPanel(
            'Nenhuma reserva nesta lista.',
            detail: bookingFilter == 'Próximas'
                ? 'Quando uma reserva for confirmada, ela aparecerá aqui.'
                : 'Escolha outra opção para consultar a sua agenda.',
            icon: Icons.event_note_outlined,
          )
        else
          ...list.map(bookingCard),
      ],
    );
  }

  Widget bookingCard(Map<String, dynamic> b, {bool featured = false}) {
    final future =
        b['status'] == 'confirmed' &&
        DateTime.parse(b['start']).isAfter(DateTime.now());
    final d = DateTime.parse(
      b['start'],
    ).toUtc().subtract(const Duration(hours: 3));
    final label = bookingLabel(b);
    return Padding(
      padding: EdgeInsets.only(bottom: featured ? 0 : 16),
      child: box(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 18,
              runSpacing: 16,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  width: 70,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: pale,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Text(
                        DateFormat('MMM', 'pt_BR').format(d).toUpperCase(),
                        style: const TextStyle(
                          fontSize: 12,
                          color: teal,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '${d.day}',
                        style: const TextStyle(
                          fontSize: 29,
                          fontWeight: FontWeight.w600,
                          color: teal,
                          height: 1.15,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: featured ? 230 : 280,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        b['room_name'],
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${DateFormat('EEEE', 'pt_BR').format(d)} · ${when(b['start']).split(' · ').last}–${when(b['end']).split(' · ').last}',
                        style: const TextStyle(color: muted, fontSize: 14),
                      ),
                      if (role != 'client')
                        Text(
                          b['client_name'],
                          style: const TextStyle(color: muted, fontSize: 14),
                        ),
                    ],
                  ),
                ),
                status(
                  label,
                  label == 'Cancelada'
                      ? const Color(0xffbe4350)
                      : label == 'Concluída'
                      ? muted
                      : teal,
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Divider(),
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 16,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${money(b['total'])} · ${b['payment']}',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      b['id'],
                      style: const TextStyle(fontSize: 12, color: muted),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => calendarDownload(b),
                      icon: const Icon(Icons.calendar_today_outlined, size: 16),
                      label: const Text('Calendário'),
                    ),
                    if (future)
                      TextButton(
                        onPressed: () => confirm(
                          'Cancelar reserva?',
                          'A sala voltará a ficar disponível neste horário.',
                          () => act('cancel', {'id': b['id']}),
                        ),
                        child: const Text(
                          'Cancelar',
                          style: TextStyle(color: Color(0xffbe4350)),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void download(String text, String name, String mime) =>
      downloadFile(text, name, mime);
  void calendarDownload(Map b) {
    String d(String s) =>
        '${DateTime.parse(s).toUtc().toIso8601String().replaceAll(RegExp('[-:]'), '').split('.').first}Z';
    download(
      'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//HubWork//PT-BR\r\nBEGIN:VEVENT\r\nUID:${b['id']}@hubwork\r\nDTSTAMP:${d(DateTime.now().toIso8601String())}\r\nDTSTART:${d(b['start'])}\r\nDTEND:${d(b['end'])}\r\nSUMMARY:${b['room_name']}\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n',
      '${b['id']}.ics',
      'text/calendar',
    );
  }

  void roomEditor(Map<String, dynamic>? r) {
    final values = {
      for (final k in ['name', 'location', 'description'])
        k: TextEditingController(text: r?[k]?.toString() ?? ''),
      'capacity': TextEditingController(
        text: r?['capacity']?.toString() ?? '4',
      ),
      'price': TextEditingController(
        text: ((r?['price'] as num? ?? 5000) / 100).toString(),
      ),
    };
    String cat = r?['category'] ?? 'Executiva',
        st = r?['status'] ?? 'available',
        image = r?['image']?.toString().split('/').last ?? 'executiva.jpeg';
    final form = GlobalKey<FormState>();
    bool saving = false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: Form(
                key: form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    title(r == null ? 'Cadastrar sala' : 'Editar sala'),
                    for (final k in values.keys)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: TextFormField(
                          controller: values[k],
                          maxLines: k == 'description' ? 3 : 1,
                          keyboardType: ['price', 'capacity'].contains(k)
                              ? TextInputType.number
                              : TextInputType.text,
                          decoration: InputDecoration(
                            labelText: {
                              'name': 'Nome',
                              'location': 'Localização',
                              'description': 'Descrição',
                              'capacity': 'Capacidade',
                              'price': 'Preço por hora (R\$)',
                            }[k],
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return 'Preencha este campo.';
                            }
                            if (k == 'capacity' &&
                                (int.tryParse(v) == null ||
                                    int.parse(v) < 1 ||
                                    int.parse(v) > 500)) {
                              return 'Use uma capacidade de 1 a 500 pessoas.';
                            }
                            if (k == 'price' &&
                                (double.tryParse(v.replaceAll(',', '.')) ==
                                        null ||
                                    double.parse(v.replaceAll(',', '.')) < 1)) {
                              return 'Use um valor a partir de R\$ 1,00.';
                            }
                            return null;
                          },
                        ),
                      ),
                    DropdownButtonFormField<String>(
                      initialValue: cat,
                      decoration: const InputDecoration(labelText: 'Categoria'),
                      items: ['Executiva', 'Consultório', 'Reunião', 'Estúdio']
                          .map(
                            (s) => DropdownMenuItem(value: s, child: Text(s)),
                          )
                          .toList(),
                      onChanged: (v) => cat = v!,
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: st,
                      decoration: const InputDecoration(
                        labelText: 'Disponibilidade',
                      ),
                      items:
                          {
                                'available': 'Disponível',
                                'maintenance': 'Em manutenção',
                                'inactive': 'Indisponível',
                              }.entries
                              .map(
                                (e) => DropdownMenuItem(
                                  value: e.key,
                                  child: Text(e.value),
                                ),
                              )
                              .toList(),
                      onChanged: (v) => st = v!,
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: image,
                      decoration: const InputDecoration(labelText: 'Imagem'),
                      items:
                          [
                                'executiva.jpeg',
                                'consultorio.jpeg',
                                'estudio.jpeg',
                                'reuniao.jpeg',
                                'coworking.jpeg',
                              ]
                              .map(
                                (s) => DropdownMenuItem(
                                  value: s,
                                  child: Text(s.split('.').first),
                                ),
                              )
                              .toList(),
                      onChanged: (v) => image = v!,
                    ),
                    const SizedBox(height: 24),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        TextButton(
                          onPressed: saving ? null : () => Navigator.pop(ctx),
                          child: const Text('Voltar'),
                        ),
                        FilledButton(
                          onPressed: saving
                              ? null
                              : () async {
                                  if (!form.currentState!.validate()) return;
                                  set(() => saving = true);
                                  final ok = await act('room', {
                                    'id': r?['id'],
                                    for (final e in values.entries)
                                      e.key: e.key == 'price'
                                          ? e.value.text.replaceAll(',', '.')
                                          : e.value.text,
                                    'category': cat,
                                    'status': st,
                                    'image': image,
                                  });
                                  if (!ctx.mounted) return;
                                  if (ok) {
                                    Navigator.pop(ctx);
                                    toast('Sala salva com sucesso.');
                                  } else {
                                    set(() => saving = false);
                                  }
                                },
                          child: Text(saving ? 'Salvando…' : 'Salvar sala'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ).then((_) {
      for (final v in values.values) {
        v.dispose();
      }
    });
  }

  Widget usersView() {
    final users = rows('users')
        .where(
          (u) => '${u['name']} ${u['email']}'.toLowerCase().contains(
            userQuery.toLowerCase(),
          ),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading(
          'Usuários',
          eyebrow: 'ADMINISTRAÇÃO',
          subtitle: 'Pessoas, perfis e acesso ao HubWork.',
        ),
        statGrid([
          StatCard(
            label: 'Pessoas cadastradas',
            value: rows('users').length.toString(),
            icon: Icons.people_outline,
          ),
          StatCard(
            label: 'Clientes',
            value: rows(
              'users',
            ).where((u) => u['role'] == 'client').length.toString(),
            icon: Icons.person_outline,
          ),
          StatCard(
            label: 'Profissionais',
            value: rows(
              'users',
            ).where((u) => u['role'] == 'professional').length.toString(),
            icon: Icons.business_center_outlined,
          ),
        ]),
        const SizedBox(height: 24),
        TextField(
          controller: peopleSearch,
          decoration: const InputDecoration(
            hintText: 'Buscar por nome ou e-mail',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (v) => setState(() => userQuery = v),
        ),
        const SizedBox(height: 20),
        if (users.isEmpty)
          empty('Nenhum usuário encontrado.')
        else
          box(
            Column(
              children: [
                for (var i = 0; i < users.length; i++) ...[
                  _userRow(users[i]),
                  if (i < users.length - 1)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Divider(),
                    ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _userRow(Map<String, dynamic> u) => Wrap(
    spacing: 24,
    runSpacing: 16,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      SizedBox(
        width: 270,
        child: Row(
          children: [
            userAvatar(u, 23, const TextStyle(color: teal)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    u['name'],
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    u['email'],
                    style: const TextStyle(fontSize: 13, color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      if (u['role'] == 'admin')
        status('Administrador', navy)
      else
        SizedBox(
          width: 200,
          child: DropdownButtonFormField<String>(
            initialValue: u['role'],
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Perfil'),
            items: const [
              DropdownMenuItem(value: 'client', child: Text('Cliente')),
              DropdownMenuItem(
                value: 'professional',
                child: Text('Profissional'),
              ),
            ],
            onChanged: busy
                ? null
                : (v) => confirm(
                    'Alterar perfil?',
                    'As permissões deste usuário serão atualizadas.',
                    () => act('user', {
                      'id': u['id'],
                      'role': v,
                      'active': u['active'] == 1,
                    }),
                  ),
          ),
        ),
      if (u['role'] != 'admin')
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(
              value: u['active'] == 1,
              onChanged: busy
                  ? null
                  : (v) => confirm(
                      v ? 'Ativar usuário?' : 'Desativar usuário?',
                      'O acesso à conta será atualizado.',
                      () => act('user', {
                        'id': u['id'],
                        'role': u['role'],
                        'active': v,
                      }),
                    ),
            ),
            const SizedBox(width: 8),
            Text(
              u['active'] == 1 ? 'Ativo' : 'Inativo',
              style: const TextStyle(fontSize: 14, color: muted),
            ),
          ],
        )
      else
        status('Ativo', teal),
    ],
  );

  Widget reports() {
    final now = DateTime.now().toUtc().subtract(const Duration(hours: 3));
    final today = DateTime.utc(now.year, now.month, now.day, 3);
    final begin = reportPeriod == 'Este mês'
        ? DateTime.utc(now.year, now.month, 1, 3)
        : reportPeriod == 'Últimos 30 dias'
        ? today.subtract(const Duration(days: 29))
        : today;
    final end = reportPeriod == 'Este mês'
        ? DateTime.utc(now.year, now.month + 1, 1, 3)
        : reportPeriod == 'Últimos 30 dias'
        ? today.add(const Duration(days: 1))
        : today.add(const Duration(days: 30));
    final period = bookings.where((b) {
      final start = DateTime.parse(b['start']);
      return !start.isBefore(begin) && start.isBefore(end);
    }).toList();
    final confirmed = period.where((b) => b['status'] == 'confirmed').toList();
    final total = confirmed.fold<num>(0, (s, b) => s + (b['total'] as num));
    final hours = confirmed.fold<double>(
      0,
      (s, b) =>
          s +
          DateTime.parse(
                b['end'],
              ).difference(DateTime.parse(b['start'])).inMinutes /
              60,
    );
    final ranking =
        rooms
            .where(
              (r) => role != 'professional' || r['owner_id'] == user!['id'],
            )
            .toList()
          ..sort(
            (a, b) => confirmed
                .where((r) => r['room_id'] == b['id'])
                .length
                .compareTo(
                  confirmed.where((r) => r['room_id'] == a['id']).length,
                ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          page,
          eyebrow: 'ACOMPANHAMENTO',
          subtitle:
              'Uma visão dos espaços e dos valores previstos em reservas.',
          action: button(
            'Exportar CSV',
            () => download(
              'Reserva;Sala;Cliente;Início;Fim;Valor;Status\n${period.map((b) => [b['id'], b['room_name'], b['client_name'], b['start'], b['end'], money(b['total']), bookingLabel(b)].map((s) => '"${s.toString().replaceAll('"', '""')}"').join(';')).join('\n')}',
              'hubwork-relatorio.csv',
              'text/csv;charset=utf-8',
            ),
            icon: Icons.download_outlined,
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final v in ['Este mês', 'Últimos 30 dias', 'Próximos 30 dias'])
              ChoiceChip(
                label: Text(v),
                selected: reportPeriod == v,
                showCheckmark: false,
                onSelected: (_) => setState(() => reportPeriod = v),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          '${DateFormat('dd/MM/yyyy').format(begin.subtract(const Duration(hours: 3)))} a ${DateFormat('dd/MM/yyyy').format(end.subtract(const Duration(hours: 3, days: 1)))} · horário de São Paulo',
          style: const TextStyle(fontSize: 13, color: muted),
        ),
        const SizedBox(height: 24),
        statGrid([
          StatCard(
            label: 'Valor previsto',
            value: money(total),
            icon: Icons.account_balance_wallet_outlined,
            note: 'Não representa pagamentos recebidos',
          ),
          StatCard(
            label: 'Reservas confirmadas',
            value: confirmed.length.toString(),
            icon: Icons.event_available_outlined,
            note:
                '${period.where((b) => b['status'] == 'cancelled').length} canceladas no período',
          ),
          StatCard(
            label: 'Horas reservadas',
            value: '${hours.toStringAsFixed(hours % 1 == 0 ? 0 : 1)}h',
            icon: Icons.schedule_outlined,
            note: 'Soma das reservas confirmadas',
          ),
        ]),
        const SizedBox(height: 24),
        ResponsiveColumns(
          main: WeekUsage(bookings: bookings),
          aside: box(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Reservas por sala',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                const Text(
                  'No período selecionado',
                  style: TextStyle(fontSize: 13, color: muted),
                ),
                const SizedBox(height: 24),
                if (ranking.isEmpty)
                  const Text(
                    'Nenhuma sala cadastrada.',
                    style: TextStyle(color: muted),
                  )
                else
                  for (final r in ranking)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r['name'],
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 8),
                          LinearProgressIndicator(
                            value: confirmed.isEmpty
                                ? 0
                                : confirmed
                                          .where((b) => b['room_id'] == r['id'])
                                          .length /
                                      confirmed.length,
                            minHeight: 6,
                            borderRadius: BorderRadius.circular(5),
                            backgroundColor: canvas,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${confirmed.where((b) => b['room_id'] == r['id']).length} reservas',
                            style: const TextStyle(fontSize: 13, color: muted),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        if (period.isEmpty)
          const EmptyPanel(
            'Nenhuma reserva neste período.',
            detail: 'Altere o período para consultar outras datas.',
            icon: Icons.bar_chart_rounded,
          )
        else
          ...period.take(6).map(bookingCard),
      ],
    );
  }

  Widget sensors() {
    final owned = rooms
        .where((r) => role != 'professional' || r['owner_id'] == user!['id'])
        .toList();
    final connected = owned.where((r) => r['sensor'] != 'offline').length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          'Hub Room',
          eyebrow: 'OCUPAÇÃO DOS ESPAÇOS',
          subtitle:
              'Presença física e disponibilidade de reserva, lado a lado.',
          action: button('Atualizar leitura', refresh, icon: Icons.refresh),
        ),
        if (role == 'admin') ...[liveHubRoom(), const SizedBox(height: 24)],
        statGrid([
          StatCard(
            label: 'Salas com leitura',
            value: connected.toString(),
            icon: Icons.sensors,
            note: '${owned.length} salas monitoradas no painel',
          ),
          StatCard(
            label: 'Último estado em uso',
            value: owned
                .where((r) => r['sensor'] == 'occupied')
                .length
                .toString(),
            icon: Icons.people_outline,
            note: 'Check-in informado pelo dispositivo',
          ),
          StatCard(
            label: 'Sem leitura',
            value: owned
                .where((r) => r['sensor'] == 'offline')
                .length
                .toString(),
            icon: Icons.sensors_off_outlined,
            note: 'Aguardando a primeira mensagem',
          ),
        ]),
        const SizedBox(height: 24),
        const HubPanel(
          color: pale,
          padding: EdgeInsets.all(20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, color: teal, size: 23),
              SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Reservas indicam horários agendados. O Hub Room registra check-in e movimento. Confira quando a mensagem foi recebida: uma leitura antiga não confirma a ocupação atual.',
                  style: TextStyle(fontSize: 15, height: 1.5),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        if (owned.isEmpty)
          empty('Nenhuma sala para acompanhar.')
        else
          grid(
            owned
                .map(
                  (r) => box(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: canvas,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                r['sensor'] == 'offline'
                                    ? Icons.sensors_off_outlined
                                    : Icons.sensors,
                                color: teal,
                              ),
                            ),
                            const Spacer(),
                            status(
                              r['sensor'] == 'offline'
                                  ? 'Sem leitura'
                                  : 'Leitura registrada',
                              r['sensor'] == 'offline' ? muted : teal,
                            ),
                          ],
                        ),
                        const SizedBox(height: 22),
                        Text(
                          r['name'],
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          r['location'],
                          style: const TextStyle(fontSize: 14, color: muted),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Divider(),
                        ),
                        LabelValue(
                          'Último estado recebido',
                          r['sensor'] == 'offline'
                              ? 'Sem informação'
                              : r['sensor'] == 'occupied'
                              ? 'Em uso · check-in'
                              : r['sensor'] == 'motion'
                              ? 'Movimento sem check-in'
                              : 'Sem uso confirmado',
                        ),
                        LabelValue('Reservas', roomLabel(r)),
                        const SizedBox(height: 12),
                        Text(
                          r['sensor_at'] == null
                              ? 'Nenhuma leitura recebida'
                              : 'Recebida pelo painel: ${when(r['sensor_at'])}',
                          style: const TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                    ),
                  ),
                )
                .toList(),
          ),
      ],
    );
  }

  Future<void> changePhoto() async {
    final file = await pickPhoto();
    if (file == null) return;
    await act('avatar', {
      'bytes': file.bytes,
      'type': file.type,
      'old': user!['avatar'],
    });
  }

  Widget profile() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionHeading(
        'Meu perfil',
        eyebrow: 'SUA CONTA',
        subtitle: 'Seus dados, segurança e preferências.',
      ),
      HubPanel(
        child: Wrap(
          spacing: 22,
          runSpacing: 18,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            userAvatar(
              user!,
              36,
              const TextStyle(
                fontSize: 30,
                color: teal,
                fontWeight: FontWeight.w500,
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user!['name'],
                  style: const TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  user!['email'],
                  style: const TextStyle(fontSize: 15, color: muted),
                ),
                const SizedBox(height: 10),
                status(roleName, teal),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 4,
                  children: [
                    TextButton.icon(
                      onPressed: busy ? null : changePhoto,
                      icon: const Icon(Icons.photo_camera_outlined, size: 18),
                      label: const Text('Trocar foto'),
                    ),
                    if (avatarUrl(user!) != null)
                      TextButton.icon(
                        onPressed: busy
                            ? null
                            : () => act('avatar', {'old': user!['avatar']}),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Remover foto'),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 24),
      ProfileForm(
        user: user!,
        busy: busy,
        onSave: (v) => act('profile', v),
        onPassword: (v) => act('password', v),
      ),
      const SizedBox(height: 24),
      HubPanel(
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text(
            'Notificações no HubWork',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
          ),
          subtitle: const Text(
            'Receba avisos sobre reservas e chamados de suporte.',
            style: TextStyle(fontSize: 15, color: muted),
          ),
          value: user!['notifications'] == 1,
          onChanged: busy ? null : (v) => act('settings', {'notifications': v}),
        ),
      ),
    ],
  );

  void notices() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Notificações'),
        content: SizedBox(
          width: 450,
          child: rows('notices').isEmpty
              ? const Text('Nenhuma notificação por enquanto.')
              : ListView(
                  shrinkWrap: true,
                  children: rows('notices')
                      .map(
                        (n) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            n['read'] == 1
                                ? Icons.notifications_none
                                : Icons.notifications_active,
                            color: teal,
                          ),
                          title: Text(n['message']),
                          subtitle: Text(when(n['created'])),
                        ),
                      )
                      .toList(),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fechar'),
          ),
          TextButton(
            onPressed: () async {
              if (await act('read') && ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Marcar como lidas'),
          ),
        ],
      ),
    );
  }

  Widget support() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionHeading(
        'Ajuda e suporte',
        eyebrow: 'ESTAMOS POR AQUI',
        subtitle: 'Tire suas dúvidas e acompanhe seus chamados.',
      ),
      ResponsiveColumns(
        main: SupportForm(busy: busy, onSend: (v) => act('ticket', v)),
        aside: box(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Dúvidas frequentes',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              for (final faq in {
                'Como cancelar uma reserva?':
                    'Abra sua agenda e escolha Cancelar. Reservas futuras confirmadas podem ser canceladas.',
                'Qual é o horário de funcionamento?':
                    'Das 08h às 20h, no horário de São Paulo. As reservas têm duração de 1 a 12 horas completas.',
                'O pagamento acontece aqui?':
                    'Sim. Na reserva você escolhe cartão de crédito (em até 6x sem juros), PIX ou pagamento no local. Nesta versão de demonstração o cartão não é cobrado.',
                'Por que o sensor está desconectado?':
                    'O Hub Room precisa receber dados do ESP32. Sem uma leitura real, a presença física não pode ser confirmada.',
              }.entries)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 16),
                  title: Text(
                    faq.key,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  children: [
                    Text(
                      faq.value,
                      style: const TextStyle(
                        fontSize: 14,
                        color: muted,
                        height: 1.6,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 30),
      const Text(
        'Acompanhe seus chamados',
        style: TextStyle(fontSize: 23, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 18),
      if (rows('tickets').isEmpty)
        const EmptyPanel(
          'Você ainda não tem chamados.',
          detail: 'Quando enviar uma dúvida, o andamento aparecerá aqui.',
          icon: Icons.forum_outlined,
        )
      else
        ...rows('tickets').map(
          (t) => Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: box(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 16,
                    runSpacing: 12,
                    children: [
                      Text(
                        t['subject'],
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      status(
                        t['status'] == 'closed' ? 'Concluído' : 'Em aberto',
                        t['status'] == 'closed' ? muted : teal,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    t['message'],
                    style: const TextStyle(fontSize: 16, height: 1.6),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Divider(),
                  ),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${t['id']} · ${when(t['created'])}',
                        style: const TextStyle(fontSize: 13, color: muted),
                      ),
                      if (role == 'admin' && t['status'] != 'closed')
                        OutlinedButton(
                          onPressed: () => confirm(
                            'Concluir chamado?',
                            'O chamado será marcado como concluído.',
                            () => act('resolveTicket', {'id': t['id']}),
                          ),
                          child: const Text('Concluir chamado'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );
}

class AuthForm extends StatefulWidget {
  final String mode;
  final bool busy;
  final ValueChanged<String> onMode;
  final Future<bool> Function(String, Map<String, dynamic>) onSubmit;
  const AuthForm({
    super.key,
    required this.mode,
    required this.busy,
    required this.onMode,
    required this.onSubmit,
  });
  @override
  State<AuthForm> createState() => _AuthFormState();
}

class _AuthFormState extends State<AuthForm> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(),
      email = TextEditingController(),
      password = TextEditingController();
  String role = 'client';
  bool visible = false;
  @override
  void dispose() {
    name.dispose();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Widget roleCard(String value, IconData icon, String title, String sub) {
    final selected = role == value;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => setState(() => role = value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? pale : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? teal : const Color(0xffd9e2e8),
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: selected ? teal : navy, size: 22),
                const Spacer(),
                Icon(
                  selected ? Icons.check_circle : Icons.circle_outlined,
                  size: 18,
                  color: selected ? teal : const Color(0xffc3cfd6),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            Text(sub, style: const TextStyle(fontSize: 12.5, color: muted)),
          ],
        ),
      ),
    );
  }

  /// Barra simples de força da senha no cadastro.
  Widget strength() {
    final p = password.text;
    var score = 0;
    if (p.length >= 8) score++;
    if (p.length >= 12) score++;
    if (RegExp(r'[A-Z]').hasMatch(p) && RegExp(r'[a-z]').hasMatch(p)) score++;
    if (RegExp(r'\d').hasMatch(p)) score++;
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(p)) score++;
    final level = score <= 1
        ? 0
        : score <= 3
        ? 1
        : 2;
    const colors = [Color(0xffc2410c), Color(0xffa96b10), teal];
    const labels = ['Senha fraca', 'Senha média', 'Senha forte'];
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          for (var i = 0; i < 3; i++) ...[
            Expanded(
              child: Container(
                height: 5,
                decoration: BoxDecoration(
                  color: i <= level ? colors[level] : line,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          const SizedBox(width: 4),
          Text(
            labels[level],
            style: TextStyle(fontSize: 12.5, color: colors[level]),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final register = widget.mode == 'register',
        recover = widget.mode == 'recover';
    return Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            register
                ? 'Crie sua conta'
                : recover
                ? 'Recupere seu acesso'
                : 'Bom ter você de volta!',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w600,
              letterSpacing: -.6,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            register
                ? 'Escolha seu perfil e comece a usar o HubWork.'
                : recover
                ? 'Registraremos sua solicitação para o administrador.'
                : 'Entre para encontrar e gerenciar seus espaços.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: muted, fontSize: 16),
          ),
          const SizedBox(height: 28),
          if (register) ...[
            TextFormField(
              controller: name,
              decoration: const InputDecoration(
                labelText: 'Nome completo',
                prefixIcon: Icon(Icons.person_outline),
              ),
              validator: (v) => v!.trim().isEmpty ? 'Digite seu nome.' : null,
            ),
            const SizedBox(height: 16),
            const Text('Eu sou', style: TextStyle(fontSize: 14, color: muted)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: roleCard(
                    'client',
                    Icons.event_seat_outlined,
                    'Cliente',
                    'Quero reservar salas',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: roleCard(
                    'professional',
                    Icons.business_center_outlined,
                    'Profissional',
                    'Quero oferecer salas',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          TextFormField(
            controller: email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(
              labelText: 'E-mail',
              prefixIcon: Icon(Icons.mail_outline),
            ),
            validator: (v) =>
                v != null &&
                    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v.trim())
                ? null
                : 'Digite um e-mail válido.',
          ),
          const SizedBox(height: 16),
          if (!recover) ...[
            TextFormField(
              controller: password,
              obscureText: !visible,
              autofillHints: [
                register ? AutofillHints.newPassword : AutofillHints.password,
              ],
              onChanged: register ? (_) => setState(() {}) : null,
              decoration: InputDecoration(
                labelText: 'Senha',
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  tooltip: visible ? 'Ocultar senha' : 'Mostrar senha',
                  onPressed: () => setState(() => visible = !visible),
                  icon: Icon(visible ? Icons.visibility_off : Icons.visibility),
                ),
              ),
              validator: (v) => v == null || v.length < (register ? 8 : 1)
                  ? register
                        ? 'Use pelo menos 8 caracteres.'
                        : 'Digite sua senha.'
                  : null,
            ),
            if (register && password.text.isNotEmpty) strength(),
            const SizedBox(height: 12),
          ],
          if (!register && !recover)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => widget.onMode('recover'),
                child: const Text('Esqueci minha senha'),
              ),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            iconAlignment: IconAlignment.end,
            icon: widget.busy
                ? const SizedBox.shrink()
                : const Icon(Icons.arrow_forward_rounded, size: 20),
            onPressed: widget.busy
                ? null
                : () async {
                    if (form.currentState!.validate()) {
                      await widget.onSubmit(widget.mode, {
                        'name': name.text,
                        'email': email.text,
                        'password': password.text,
                        'role': role,
                      });
                    }
                  },
            label: Text(
              widget.busy
                  ? 'Aguarde…'
                  : register
                  ? 'Criar conta'
                  : recover
                  ? 'Solicitar recuperação'
                  : 'Entrar',
            ),
          ),
          const SizedBox(height: 16),
          TextButton(
            onPressed: () =>
                widget.onMode(register || recover ? 'login' : 'register'),
            child: Text(
              register || recover
                  ? 'Já tenho conta. Entrar'
                  : 'Ainda não tenho conta. Cadastrar',
            ),
          ),
          TextButton(
            onPressed: () => widget.onMode('welcome'),
            child: const Text('Voltar ao início'),
          ),
        ],
      ),
    );
  }
}

class ProfileForm extends StatefulWidget {
  final Map<String, dynamic> user;
  final bool busy;
  final Future<bool> Function(Map<String, dynamic>) onSave, onPassword;
  const ProfileForm({
    super.key,
    required this.user,
    required this.busy,
    required this.onSave,
    required this.onPassword,
  });
  @override
  State<ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<ProfileForm> {
  late final controllers = {
    for (final k in ['name', 'email', 'phone', 'company'])
      k: TextEditingController(text: widget.user[k]?.toString() ?? ''),
  };
  final current = TextEditingController(), password = TextEditingController();
  final form = GlobalKey<FormState>();
  @override
  void dispose() {
    for (final c in controllers.values) {
      c.dispose();
    }
    current.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ResponsiveColumns(
    breakpoint: 950,
    asideWidth: 350,
    main: HubPanel(
      child: Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Dados pessoais',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            const Text(
              'Mantenha seus dados de contato atualizados.',
              style: TextStyle(fontSize: 14, color: muted),
            ),
            const SizedBox(height: 24),
            for (final e in controllers.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: TextFormField(
                  controller: e.value,
                  keyboardType: e.key == 'email'
                      ? TextInputType.emailAddress
                      : e.key == 'phone'
                      ? TextInputType.phone
                      : TextInputType.text,
                  decoration: InputDecoration(
                    labelText: {
                      'name': 'Nome completo',
                      'email': 'E-mail',
                      'phone': 'Telefone',
                      'company': 'Empresa',
                    }[e.key],
                  ),
                  validator: (v) {
                    if (['name', 'email'].contains(e.key) &&
                        (v == null || v.trim().isEmpty)) {
                      return 'Preencha este campo.';
                    }
                    if (e.key == 'email' &&
                        !RegExp(
                          r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                        ).hasMatch(v!.trim())) {
                      return 'Digite um e-mail válido.';
                    }
                    return null;
                  },
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: widget.busy
                    ? null
                    : () async {
                        if (form.currentState!.validate() &&
                            await widget.onSave({
                              for (final e in controllers.entries)
                                e.key: e.value.text,
                            }) &&
                            context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Perfil atualizado.')),
                          );
                        }
                      },
                child: const Text('Salvar alterações'),
              ),
            ),
          ],
        ),
      ),
    ),
    aside: HubPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.shield_outlined, color: teal, size: 28),
          const SizedBox(height: 14),
          const Text(
            'Segurança da conta',
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          const Text(
            'Escolha uma senha que só você conheça.',
            style: TextStyle(fontSize: 14, color: muted),
          ),
          const SizedBox(height: 24),
          TextField(
            controller: current,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Senha atual'),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: password,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Nova senha',
              helperText: 'Mínimo de 8 caracteres',
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton(
            onPressed: widget.busy
                ? null
                : () async {
                    if (await widget.onPassword({
                      'current': current.text,
                      'password': password.text,
                    })) {
                      current.clear();
                      password.clear();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Senha atualizada.')),
                        );
                      }
                    }
                  },
            child: const Text('Atualizar senha'),
          ),
        ],
      ),
    ),
  );
}

class SupportForm extends StatefulWidget {
  final bool busy;
  final Future<bool> Function(Map<String, dynamic>) onSend;
  const SupportForm({super.key, required this.busy, required this.onSend});
  @override
  State<SupportForm> createState() => _SupportFormState();
}

class _SupportFormState extends State<SupportForm> {
  final subject = TextEditingController(), message = TextEditingController();
  final form = GlobalKey<FormState>();
  @override
  void dispose() {
    subject.dispose();
    message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Envie uma mensagem',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            const Text(
              'Descreva sua dúvida para o administrador do espaço.',
              style: TextStyle(fontSize: 14, color: muted),
            ),
            const SizedBox(height: 24),
            TextFormField(
              controller: subject,
              decoration: const InputDecoration(labelText: 'Assunto'),
              validator: (v) => v!.trim().isEmpty ? 'Digite um assunto.' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: message,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Como podemos ajudar?',
              ),
              validator: (v) =>
                  v!.trim().isEmpty ? 'Descreva sua dúvida.' : null,
            ),
            const SizedBox(height: 20),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: widget.busy
                    ? null
                    : () async {
                        if (form.currentState!.validate() &&
                            await widget.onSend({
                              'subject': subject.text,
                              'message': message.text,
                            })) {
                          subject.clear();
                          message.clear();
                        }
                      },
                child: const Text('Enviar chamado'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Foto de perfil da pessoa, ou a inicial do nome quando ainda não há foto.
Widget userAvatar(Map u, double radius, TextStyle style) {
  final url = avatarUrl(u);
  return CircleAvatar(
    radius: radius,
    backgroundColor: pale,
    foregroundImage: url == null ? null : NetworkImage(url),
    onForegroundImageError: url == null ? null : (_, _) {},
    child: Text(
      u['name'].toString().substring(0, 1).toUpperCase(),
      style: style,
    ),
  );
}
