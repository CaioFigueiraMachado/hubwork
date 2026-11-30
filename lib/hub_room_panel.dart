import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'design.dart';
import 'hub_room_model.dart';

class HubRoomPanel extends StatefulWidget {
  final HubRoomConnection connection;
  final Map<String, dynamic> config;
  final List<Map<String, dynamic>> rooms, bookings;
  final bool saving;
  final String? saveError;
  final VoidCallback onReconnect;
  final Future<bool> Function(String) onLink;
  const HubRoomPanel({
    super.key,
    required this.connection,
    required this.config,
    required this.rooms,
    required this.bookings,
    required this.saving,
    required this.onReconnect,
    required this.onLink,
    this.saveError,
  });
  @override
  State<HubRoomPanel> createState() => _HubRoomPanelState();
}

class _HubRoomPanelState extends State<HubRoomPanel> {
  String? selected;
  bool linking = false;
  String time(DateTime value) => DateFormat(
    'dd/MM/yyyy · HH:mm:ss',
    'pt_BR',
  ).format(value.toUtc().subtract(const Duration(hours: 3)));

  @override
  void initState() {
    super.initState();
    selected = widget.config['roomId'];
  }

  @override
  void didUpdateWidget(covariant HubRoomPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config['roomId'] != widget.config['roomId']) {
      selected = widget.config['roomId'];
    }
  }

  @override
  Widget build(BuildContext context) {
    final connection = widget.connection;
    final saved = HubRoomReading.fromJson(
      widget.config['reading'] as Map<String, dynamic>?,
    );
    final reading = connection.reading ?? saved;
    final roomId = widget.config['roomId'];
    final linked = widget.rooms.where((r) => r['id'] == roomId).firstOrNull;
    final live =
        connection.connected &&
        reading != null &&
        !reading.retained &&
        identical(reading, connection.reading);
    final color = switch (reading?.state) {
      HubRoomState.occupied => teal,
      HubRoomState.motion => const Color(0xffa5650c),
      _ => muted,
    };
    final now = DateTime.now().toUtc();
    final hasReservation =
        linked != null &&
        widget.bookings.any(
          (b) =>
              b['room_id'] == roomId &&
              b['status'] == 'confirmed' &&
              !DateTime.parse(b['start']).isAfter(now) &&
              DateTime.parse(b['end']).isAfter(now),
        );
    final needsCheckIn =
        live &&
        hasReservation &&
        reading.state != HubRoomState.occupied &&
        now.difference(reading.receivedAt).inSeconds < 30;
    final selectedExists = widget.rooms.any((r) => r['id'] == selected);

    return HubPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 16,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Icon(Icons.sensors, color: teal, size: 28),
              const Text(
                'Hub Room · Sala 01',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
              ),
              Chip(
                avatar: Icon(
                  connection.subscribed ? Icons.wifi : Icons.wifi_off,
                  color: connection.subscribed ? teal : muted,
                  size: 18,
                ),
                label: Text(connection.connectionLabel),
              ),
              TextButton.icon(
                onPressed: widget.onReconnect,
                icon: const Icon(Icons.refresh),
                label: const Text('Reconectar'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: canvas,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  hubRoomStateLabel(reading?.state),
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
                const SizedBox(height: 8),
                Text(switch (reading?.state) {
                  HubRoomState.occupied =>
                    'O botão confirmou o check-in da sala.',
                  HubRoomState.motion =>
                    'O PIR detectou movimento, mas não houve check-in.',
                  HubRoomState.unconfirmed =>
                    'Não há check-in nem movimento recente informado.',
                  null =>
                    'Ligue a simulação do ESP32 ou publique uma mensagem no TestClient.',
                }),
                if (reading != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    live
                        ? 'Mensagem recebida ao vivo'
                        : connection.reading?.retained == true
                        ? 'Última mensagem guardada pelo broker'
                        : 'Última leitura salva no HubWork',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    'Recebida pelo painel: ${time(saved?.payload == reading.payload ? saved!.receivedAt : reading.receivedAt)}',
                    style: const TextStyle(fontSize: 14, color: muted),
                  ),
                  const SizedBox(height: 8),
                  SelectableText(
                    reading.payload,
                    style: const TextStyle(fontSize: 14),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'O sketch envia apenas mudanças de estado. A conexão com o broker e uma mensagem guardada não confirmam que o ESP32 continua ligado. Ausência de movimento também não garante que a sala esteja vazia.',
            style: TextStyle(fontSize: 14, color: muted, height: 1.5),
          ),
          if (connection.error != null || widget.saveError != null) ...[
            const SizedBox(height: 12),
            Text(
              widget.saveError ?? connection.error!,
              style: const TextStyle(color: Color(0xffa5650c)),
            ),
          ],
          if (widget.saving) ...[
            const SizedBox(height: 10),
            const Text(
              'Salvando leitura…',
              style: TextStyle(fontSize: 14, color: muted),
            ),
          ],
          if (needsCheckIn) ...[
            const SizedBox(height: 14),
            const Text(
              'Reserva em andamento sem check-in informado. Confira a sala antes de tomar uma ação.',
              style: TextStyle(
                color: Color(0xffa5650c),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Divider(),
          ),
          Text(
            linked == null
                ? 'Vincule a Sala 01 a uma sala do HubWork'
                : 'Sala vinculada: ${linked['name']}',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey('iot-room-$selected'),
            initialValue: selectedExists ? selected : null,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Sala monitorada pelo ESP32',
            ),
            items: widget.rooms
                .map(
                  (r) => DropdownMenuItem<String>(
                    value: r['id'],
                    child: Text(r['name'], overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: linking
                ? null
                : (value) => setState(() => selected = value),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: selected == null || !selectedExists || linking
                  ? null
                  : () async {
                      setState(() => linking = true);
                      await widget.onLink(selected!);
                      if (mounted) setState(() => linking = false);
                    },
              icon: const Icon(Icons.link),
              label: Text(linking ? 'Salvando…' : 'Salvar vínculo'),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'As mudanças são recebidas enquanto esta conta administrativa está aberta. Ao voltar, o painel consulta a última mensagem guardada.',
            style: TextStyle(fontSize: 14, color: muted),
          ),
        ],
      ),
    );
  }
}
