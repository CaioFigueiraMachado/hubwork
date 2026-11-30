import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'design.dart';

class WeekUsage extends StatelessWidget {
  final List<Map<String, dynamic>> bookings;
  const WeekUsage({super.key, required this.bookings});
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now().toUtc().subtract(const Duration(hours: 3));
    final monday = DateTime.utc(
      now.year,
      now.month,
      now.day - (now.weekday - 1),
      3,
    );
    final values = List.generate(7, (i) {
      final a = monday.add(Duration(days: i)),
          b = a.add(const Duration(days: 1));
      return bookings.where((r) => r['status'] == 'confirmed').fold<double>(0, (
        sum,
        r,
      ) {
        final start = DateTime.parse(r['start']),
            end = DateTime.parse(r['end']);
        if (!start.isBefore(b) || !end.isAfter(a)) return sum;
        final lo = start.isAfter(a) ? start : a, hi = end.isBefore(b) ? end : b;
        return sum + hi.difference(lo).inMinutes / 60;
      });
    });
    final max = values.fold<double>(1, (a, b) => a > b ? a : b);
    return HubPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Horas reservadas nesta semana',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          const Text(
            'Reservas confirmadas · inclui os próximos dias',
            style: TextStyle(fontSize: 13, color: muted),
          ),
          const SizedBox(height: 26),
          SizedBox(
            height: 210,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            '${values[i].toStringAsFixed(values[i] % 1 == 0 ? 0 : 1)}h',
                            style: TextStyle(
                              fontSize: 12,
                              color: i == now.weekday - 1 ? teal : muted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            height: values[i] == 0
                                ? 4
                                : (values[i] / max) * 135,
                            width: 28,
                            decoration: BoxDecoration(
                              color: i == now.weekday - 1
                                  ? teal
                                  : const Color(0xffb6d7d9),
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            [
                              'seg',
                              'ter',
                              'qua',
                              'qui',
                              'sex',
                              'sáb',
                              'dom',
                            ][i],
                            style: const TextStyle(fontSize: 12, color: muted),
                          ),
                          Text(
                            DateFormat(
                              'dd',
                            ).format(monday.add(Duration(days: i))),
                            style: const TextStyle(fontSize: 12, color: muted),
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
    );
  }
}
