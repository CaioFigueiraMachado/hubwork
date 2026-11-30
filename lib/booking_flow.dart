import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'design.dart';

/// A disponibilidade exibida vem do servidor. A confirmação verifica conflitos
/// novamente no banco, incluindo reservas feitas enquanto esta janela está aberta.
class BookingFlow extends StatefulWidget {
  final Map<String, dynamic> room;
  final Future<List<Map<String, dynamic>>> Function(DateTime) loadSlots;

  /// Registra a reserva e devolve o código dela, ou null se não deu certo.
  final Future<String?> Function(Map<String, dynamic>) onConfirm;
  final VoidCallback onSuccess;

  /// Data escolhida na barra de busca, se houver.
  final DateTime? initialDate;
  const BookingFlow({
    this.initialDate,
    super.key,
    required this.room,
    required this.loadSlots,
    required this.onConfirm,
    required this.onSuccess,
  });
  @override
  State<BookingFlow> createState() => _BookingFlowState();
}

/// Forma de pagamento escolhida na tela de pagamento.
enum PayMethod { card, pix, local }

class _BookingFlowState extends State<BookingFlow> {
  late DateTime date;
  int duration = 1, step = 0, installments = 1;
  int? start;
  bool loading = true, sending = false;
  String error = '';
  String? code;
  PayMethod method = PayMethod.card;
  final cardForm = GlobalKey<FormState>();
  final cardNumber = TextEditingController(),
      cardName = TextEditingController(),
      cardExpiry = TextEditingController(),
      cardCvv = TextEditingController();
  List<Map<String, dynamic>> slots = [];
  int requestNumber = 0;
  DateTime get today {
    final n = DateTime.now().toUtc().subtract(const Duration(hours: 3));
    return DateTime(n.year, n.month, n.day);
  }

  DateTime time(int hour) =>
      DateTime.utc(date.year, date.month, date.day, hour + 3);
  bool free(int hour) {
    final s = time(hour), e = s.add(Duration(hours: duration));
    return hour + duration <= 20 &&
        s.isAfter(DateTime.now()) &&
        !slots.any(
          (b) =>
              DateTime.parse(b['start']).isBefore(e) &&
              DateTime.parse(b['end']).isAfter(s),
        );
  }

  String currency(num n) =>
      NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(n / 100);
  @override
  void initState() {
    super.initState();
    final wanted = widget.initialDate;
    date = wanted != null && !wanted.isBefore(today)
        ? DateTime(wanted.year, wanted.month, wanted.day)
        : today.add(const Duration(days: 1));
    fetch();
  }

  @override
  void dispose() {
    for (final c in [cardNumber, cardName, cardExpiry, cardCvv]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> fetch() async {
    final seq = ++requestNumber;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final result = await widget.loadSlots(date);
      if (!mounted || seq != requestNumber) return;
      setState(() {
        slots = result;
        loading = false;
        final available = List.generate(12, (i) => i + 8).where(free);
        if (start == null || !free(start!)) {
          start = available.isEmpty
              ? null
              : available.firstWhere(
                  (h) => h >= 9,
                  orElse: () => available.first,
                );
        }
      });
    } catch (e) {
      if (!mounted || seq != requestNumber) return;
      setState(() {
        loading = false;
        error = 'Não foi possível consultar os horários. Tente novamente.';
        start = null;
      });
    }
  }

  Future<void> pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
    );
    if (d != null && mounted) {
      setState(() => date = d);
      fetch();
    }
  }

  int get total => (widget.room['price'] as num).round() * duration;
  String get hours => start == null
      ? 'Selecione'
      : '${start.toString().padLeft(2, '0')}:00 – ${(start! + duration).toString().padLeft(2, '0')}:00';
  String get digits => cardNumber.text.replaceAll(RegExp(r'\D'), '');
  String? get brand => cardBrand(digits);

  /// Texto salvo na reserva. Do cartão ficam só a bandeira, o final e as parcelas.
  String get paymentLabel => switch (method) {
    PayMethod.pix => 'PIX',
    PayMethod.local => 'No local',
    PayMethod.card =>
      'Cartão ${brand ?? 'de crédito'} final ${digits.substring(digits.length - 4)}'
          '${installments > 1 ? ' em ${installments}x' : ''}',
  };

  Widget stage(String number, String label, int index) {
    final done = step > index, active = step == index;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CircleAvatar(
          radius: 13,
          backgroundColor: active || done ? teal : line,
          child: done
              ? const Icon(Icons.check, size: 15, color: Colors.white)
              : Text(
                  number,
                  style: TextStyle(
                    fontSize: 12,
                    color: active ? Colors.white : muted,
                  ),
                ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            color: active || done ? navy : muted,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ],
    );
  }

  Widget roomPhoto(double height) => Image.asset(
    'assets/${widget.room['image'].toString().split('/').last}',
    height: height,
    width: double.infinity,
    fit: BoxFit.cover,
    errorBuilder: (c, e, s) => Container(
      height: height,
      color: pale,
      child: const Center(
        child: Icon(Icons.meeting_room, size: 36, color: teal),
      ),
    ),
  );

  Widget summary() => HubPanel(
    color: canvas,
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.room['name'],
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          widget.room['location'],
          style: const TextStyle(fontSize: 14, color: muted),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 18),
          child: Divider(),
        ),
        LabelValue(
          'Data',
          DateFormat('dd/MM/yyyy').format(date),
          icon: Icons.calendar_today_outlined,
        ),
        LabelValue('Horário', hours, icon: Icons.schedule),
        LabelValue('Duração', '$duration ${duration == 1 ? 'hora' : 'horas'}'),
        LabelValue('Preço por hora', currency(widget.room['price'])),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Divider(),
        ),
        const Text('Valor total', style: TextStyle(fontSize: 14, color: muted)),
        Text(
          currency(total),
          style: const TextStyle(
            fontSize: 34,
            fontWeight: FontWeight.w600,
            letterSpacing: -.8,
          ),
        ),
      ],
    ),
  );

  /// Resumo do pedido, como nos sites de hotel: foto, datas e valores.
  Widget checkoutSummary() => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        roomPhoto(150),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.room['name'],
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  const Icon(Icons.place_outlined, size: 16, color: muted),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      widget.room['location'],
                      style: const TextStyle(fontSize: 14, color: muted),
                    ),
                  ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Divider(),
              ),
              LabelValue(
                'Data',
                DateFormat("EEE, dd 'de' MMM", 'pt_BR').format(date),
                icon: Icons.calendar_today_outlined,
              ),
              LabelValue('Horário', hours, icon: Icons.schedule),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Divider(),
              ),
              const Text(
                'Detalhes do preço',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              priceRow(
                '${duration}h x ${currency(widget.room['price'])}',
                currency(total),
              ),
              priceRow('Taxa de serviço', 'Grátis', color: teal),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Divider(),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Expanded(
                    child: Text(
                      'Total',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    currency(total),
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.6,
                    ),
                  ),
                ],
              ),
              if (method == PayMethod.card && installments > 1)
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '${installments}x de ${currency(total / installments)} sem juros',
                    style: const TextStyle(fontSize: 13, color: muted),
                  ),
                ),
              const SizedBox(height: 14),
              const PayPerk(
                Icons.event_available_outlined,
                'Cancelamento grátis até o horário de início',
              ),
              const PayPerk(
                Icons.bolt_outlined,
                'Confirmação imediata na sua agenda',
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget priceRow(String label, String value, {Color color = navy}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          flex: 3,
          child: Text(
            label,
            style: const TextStyle(color: muted, fontSize: 15),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          flex: 4,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ),
      ],
    ),
  );

  Widget methodTile(PayMethod m, IconData icon, String title, String sub) {
    final selected = method == m;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: sending ? null : () => setState(() => method = m),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: selected ? pale : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? teal : line,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: selected ? teal : muted,
              size: 22,
            ),
            const SizedBox(width: 12),
            Icon(icon, color: navy, size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(sub, style: const TextStyle(fontSize: 13, color: muted)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget cardFields() => Form(
    key: cardForm,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: cardNumber,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.creditCardNumber],
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(19),
            CardNumberFormatter(),
          ],
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Número do cartão',
            hintText: '0000 0000 0000 0000',
            prefixIcon: const Icon(Icons.credit_card),
            suffixIcon: brand == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(right: 14),
                    child: Center(
                      widthFactor: 1,
                      child: Text(
                        brand!,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: navy,
                        ),
                      ),
                    ),
                  ),
          ),
          validator: (_) => digits.length < 13 || !luhnValid(digits)
              ? 'Confira o número do cartão.'
              : null,
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: cardName,
          textCapitalization: TextCapitalization.characters,
          autofillHints: const [AutofillHints.creditCardName],
          decoration: const InputDecoration(
            labelText: 'Nome impresso no cartão',
            prefixIcon: Icon(Icons.person_outline),
          ),
          validator: (v) => (v ?? '').trim().length < 3
              ? 'Digite o nome como está no cartão.'
              : null,
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                controller: cardExpiry,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.creditCardExpirationDate],
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(4),
                  ExpiryFormatter(),
                ],
                decoration: const InputDecoration(
                  labelText: 'Validade',
                  hintText: 'MM/AA',
                ),
                validator: (v) => expiryValid(v ?? '', DateTime.now())
                    ? null
                    : 'Validade inválida.',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: cardCvv,
                keyboardType: TextInputType.number,
                obscureText: true,
                autofillHints: const [AutofillHints.creditCardSecurityCode],
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(4),
                ],
                decoration: InputDecoration(
                  labelText: 'CVV',
                  hintText: brand == 'Amex' ? '4 dígitos' : '3 dígitos',
                ),
                validator: (v) => (v ?? '').length == (brand == 'Amex' ? 4 : 3)
                    ? null
                    : 'CVV inválido.',
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<int>(
          initialValue: installments,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Parcelas'),
          items: [
            for (var n = 1; n <= maxInstallments(total); n++)
              DropdownMenuItem(
                value: n,
                child: Text(
                  n == 1
                      ? 'À vista · ${currency(total)}'
                      : '${n}x de ${currency(total / n)} sem juros',
                ),
              ),
          ],
          onChanged: (v) => setState(() => installments = v!),
        ),
        const SizedBox(height: 12),
        const Row(
          children: [
            Icon(Icons.info_outline, size: 16, color: muted),
            SizedBox(width: 6),
            Expanded(
              child: Text(
                'Ambiente de demonstração: nenhuma cobrança real é feita no cartão.',
                style: TextStyle(fontSize: 13, color: muted),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget methodNote(IconData icon, String text) => HubPanel(
    color: pale,
    padding: const EdgeInsets.all(18),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: teal, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Text(text, style: const TextStyle(fontSize: 14, color: navy)),
        ),
      ],
    ),
  );

  Widget paymentStep() => ResponsiveColumns(
    breakpoint: 760,
    asideWidth: 320,
    main: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xffe9f7ef),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Row(
            children: [
              Icon(Icons.lock_outline, size: 18, color: Color(0xff1d7a46)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Pagamento protegido. Os dados do cartão não ficam salvos no HubWork.',
                  style: TextStyle(fontSize: 13.5, color: Color(0xff1d5a39)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          'Como você quer pagar?',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 14),
        methodTile(
          PayMethod.card,
          Icons.credit_card,
          'Cartão de crédito',
          'Visa, Mastercard, Elo e Amex · até ${maxInstallments(total)}x sem juros',
        ),
        const SizedBox(height: 10),
        methodTile(PayMethod.pix, Icons.pix, 'PIX', 'Rápido e sem taxas'),
        const SizedBox(height: 10),
        methodTile(
          PayMethod.local,
          Icons.storefront_outlined,
          'Pagar no local',
          'Na recepção, no dia da reserva',
        ),
        const SizedBox(height: 22),
        switch (method) {
          PayMethod.card => cardFields(),
          PayMethod.pix => methodNote(
            Icons.pix,
            'Ao confirmar, sua reserva fica registrada com pagamento via PIX. O responsável pela sala envia a chave PIX para você concluir o pagamento.',
          ),
          PayMethod.local => methodNote(
            Icons.storefront_outlined,
            'Você paga direto na recepção do HubWork no dia da reserva, em dinheiro, cartão ou PIX.',
          ),
        },
      ],
    ),
    aside: checkoutSummary(),
  );

  Widget doneStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 8),
      const Center(
        child: CircleAvatar(
          radius: 34,
          backgroundColor: pale,
          child: Icon(Icons.check_rounded, size: 40, color: teal),
        ),
      ),
      const SizedBox(height: 16),
      const Text(
        'Tudo certo! Seu espaço está reservado.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
      ),
      if (code != null && code!.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text(
          'Código da reserva: $code',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 15, color: muted),
        ),
      ],
      const SizedBox(height: 22),
      HubPanel(
        color: canvas,
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            priceRow('Sala', widget.room['name']),
            priceRow('Data', DateFormat('dd/MM/yyyy').format(date)),
            priceRow('Horário', hours),
            priceRow('Pagamento', paymentLabel),
            priceRow('Total', currency(total)),
          ],
        ),
      ),
    ],
  );

  Future<void> confirm() async {
    if (method == PayMethod.card && !cardForm.currentState!.validate()) return;
    setState(() => sending = true);
    final result = await widget.onConfirm({
      'roomId': widget.room['id'],
      'start': time(start!).toIso8601String(),
      'end': time(start! + duration).toIso8601String(),
      'payment': paymentLabel,
    });
    if (!mounted) return;
    if (result != null) {
      setState(() {
        sending = false;
        code = result;
        step = 2;
      });
    } else {
      setState(() {
        sending = false;
        step = 0;
      });
      fetch();
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 920),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    [
                      'Reserve seu espaço',
                      'Pagamento',
                      'Reserva confirmada',
                    ][step],
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -.6,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Fechar reserva',
                  onPressed: sending
                      ? null
                      : step == 2
                      ? widget.onSuccess
                      : () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 22,
              runSpacing: 10,
              children: [
                stage('1', 'Data e horário', 0),
                stage('2', 'Pagamento', 1),
                stage('3', 'Confirmação', 2),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Divider(),
            ),
            if (step == 0)
              ResponsiveColumns(
                breakpoint: 720,
                asideWidth: 290,
                main: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Quando você precisa da sala?',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      onPressed: loading ? null : pickDate,
                      icon: const Icon(Icons.calendar_month_outlined, size: 20),
                      label: Text(
                        DateFormat('EEEE, dd MMMM', 'pt_BR').format(date),
                      ),
                    ),
                    const SizedBox(height: 20),
                    DropdownButtonFormField<int>(
                      initialValue: duration,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Duração da reserva',
                      ),
                      items: List.generate(
                        12,
                        (i) => DropdownMenuItem(
                          value: i + 1,
                          child: Text('${i + 1} ${i == 0 ? 'hora' : 'horas'}'),
                        ),
                      ),
                      onChanged: loading
                          ? null
                          : (v) => setState(() {
                              duration = v!;
                              if (start != null && !free(start!)) start = null;
                            }),
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'Escolha o horário de início',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Horário de São Paulo · 08h às 20h',
                      style: TextStyle(fontSize: 13, color: muted),
                    ),
                    const SizedBox(height: 14),
                    if (loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 28),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (error.isNotEmpty)
                      EmptyPanel(
                        error,
                        icon: Icons.wifi_off_rounded,
                        action: TextButton(
                          onPressed: fetch,
                          child: const Text('Tentar novamente'),
                        ),
                      )
                    else
                      LayoutBuilder(
                        builder: (ctx, c) {
                          final columns = c.maxWidth < 300 ? 3 : 4;
                          return Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (var h = 8; h < 20; h++)
                                SizedBox(
                                  width:
                                      (c.maxWidth - 8 * (columns - 1)) /
                                      columns,
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 12,
                                        horizontal: 3,
                                      ),
                                      backgroundColor: start == h
                                          ? teal
                                          : free(h)
                                          ? Colors.white
                                          : canvas,
                                      foregroundColor: start == h
                                          ? Colors.white
                                          : navy,
                                      side: BorderSide(
                                        color: start == h ? teal : line,
                                      ),
                                    ),
                                    onPressed: free(h)
                                        ? () => setState(() => start = h)
                                        : null,
                                    child: Text(
                                      '${h.toString().padLeft(2, '0')}:00',
                                      style: const TextStyle(fontSize: 14),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    const SizedBox(height: 14),
                    const Text(
                      'Horários desativados estão ocupados, já passaram ou não comportam a duração escolhida.',
                      style: TextStyle(fontSize: 13, color: muted),
                    ),
                  ],
                ),
                aside: summary(),
              )
            else if (step == 1)
              paymentStep()
            else
              doneStep(),
            const SizedBox(height: 26),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 12,
              runSpacing: 12,
              children: [
                if (step < 2)
                  OutlinedButton(
                    onPressed: sending
                        ? null
                        : () {
                            if (step == 1) {
                              setState(() => step = 0);
                            } else {
                              Navigator.pop(context);
                            }
                          },
                    child: Text(step == 1 ? 'Editar reserva' : 'Voltar'),
                  ),
                FilledButton(
                  onPressed: step == 2
                      ? widget.onSuccess
                      : sending || start == null || loading || error.isNotEmpty
                      ? null
                      : step == 0
                      ? () => setState(() => step = 1)
                      : confirm,
                  child: sending
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(switch (step) {
                          0 => 'Continuar para pagamento',
                          1 when method == PayMethod.card =>
                            'Pagar ${currency(total)}',
                          1 => 'Confirmar reserva',
                          _ => 'Ver minhas reservas',
                        }),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class PayPerk extends StatelessWidget {
  final IconData icon;
  final String text;
  const PayPerk(this.icon, this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      children: [
        Icon(icon, size: 18, color: teal),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: const TextStyle(fontSize: 13, color: navy)),
        ),
      ],
    ),
  );
}

/// Bandeira pelo início do número (as faixas do Elo vêm antes das do Visa).
String? cardBrand(String digits) {
  if (digits.isEmpty) return null;
  const elo = [
    '401178',
    '401179',
    '431274',
    '438935',
    '451416',
    '457393',
    '457631',
    '457632',
    '504175',
    '506699',
    '5067',
    '509',
    '627780',
    '636297',
    '636368',
    '650',
    '6516',
    '6550',
  ];
  if (elo.any(digits.startsWith)) return 'Elo';
  if (digits.startsWith('34') || digits.startsWith('37')) return 'Amex';
  if (digits.startsWith('4')) return 'Visa';
  final two = int.tryParse(digits.padRight(4, '0').substring(0, 2)) ?? 0;
  final four = int.tryParse(digits.padRight(4, '0').substring(0, 4)) ?? 0;
  if ((two >= 51 && two <= 55) || (four >= 2221 && four <= 2720)) {
    return 'Mastercard';
  }
  return null;
}

bool luhnValid(String digits) {
  var sum = 0;
  for (var i = 0; i < digits.length; i++) {
    var d = int.parse(digits[digits.length - 1 - i]);
    if (i.isOdd) {
      d *= 2;
      if (d > 9) d -= 9;
    }
    sum += d;
  }
  return sum % 10 == 0;
}

bool expiryValid(String value, DateTime now) {
  final m = RegExp(r'^(\d{2})/(\d{2})$').firstMatch(value);
  if (m == null) return false;
  final month = int.parse(m[1]!), year = 2000 + int.parse(m[2]!);
  if (month < 1 || month > 12) return false;
  return DateTime(year, month + 1).isAfter(now) && year <= now.year + 20;
}

/// Até 6x sem juros, com parcela mínima de R$ 20.
int maxInstallments(int totalCents) => (totalCents ~/ 2000).clamp(1, 6);

class CardNumberFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue v) {
    final d = v.text;
    final text = [
      for (var i = 0; i < d.length; i += 4)
        d.substring(i, i + 4 > d.length ? d.length : i + 4),
    ].join(' ');
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

class ExpiryFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue v) {
    final d = v.text;
    final text = d.length > 2 ? '${d.substring(0, 2)}/${d.substring(2)}' : d;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
