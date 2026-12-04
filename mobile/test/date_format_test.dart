import 'package:flutter_test/flutter_test.dart';
import 'package:upsglam/main.dart';

void main() {
  test('formats timestamps as readable Spanish local date and time', () {
    expect(
      formatReadableDateTime('2026-12-04T14:05:00'),
      '4 de diciembre de 2026, 14:05',
    );
  });

  test('converts UTC timestamps to the device local time', () {
    final utc = DateTime.utc(2026, 12, 4, 14, 5);
    final local = utc.toLocal();
    const months = [
      'enero',
      'febrero',
      'marzo',
      'abril',
      'mayo',
      'junio',
      'julio',
      'agosto',
      'septiembre',
      'octubre',
      'noviembre',
      'diciembre',
    ];
    final expected =
        '${local.day} de ${months[local.month - 1]} de ${local.year}, '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';

    expect(formatReadableDateTime(utc.toIso8601String()), expected);
  });

  test('uses a clear fallback for missing or invalid timestamps', () {
    expect(formatReadableDateTime(null), 'Fecha no disponible');
    expect(formatReadableDateTime('not-a-date'), 'Fecha no disponible');
  });
}
