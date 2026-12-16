import 'package:flutter_test/flutter_test.dart';
import 'package:np4_client/app/date_label.dart';

void main() {
  final now = DateTime(2026, 12, 16, 21, 30);

  test('date divider label distinguishes today and yesterday', () {
    expect(dateDividerLabel(DateTime(2026, 12, 16, 8), now: now), '今天');
    expect(dateDividerLabel(DateTime(2026, 12, 15, 23), now: now), '昨天');
  });

  test('date divider label keeps month/day for the same year', () {
    expect(dateDividerLabel(DateTime(2026, 3, 4), now: now), '3月4日');
  });

  test('date divider label includes year for earlier years', () {
    expect(dateDividerLabel(DateTime(2025, 12, 31), now: now), '2025年12月31日');
  });
}
