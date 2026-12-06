import 'package:dabeidushu/features/stats/finished_views.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

FinishedBook _book(String id, DateTime at) => FinishedBook(
  id: id,
  title: id,
  fileSize: 300000,
  finishedAt: at.millisecondsSinceEpoch,
  cover: const SizedBox(),
  spine: const SizedBox(),
  tone: Colors.grey,
);

void main() {
  test('书墙按月份分：最近的月份在前，每个月里先读完的在前', () {
    final books = [
      _book('a', DateTime(2025, 12, 30)),
      _book('b', DateTime(2026, 3, 2)),
      _book('c', DateTime(2026, 3, 20)),
      _book('d', DateTime(2026, 1, 5)),
    ];
    final months = FinishedWall.byMonth(books);
    expect(
      [for (final (m, _) in months) (m.year, m.month)],
      [(2026, 3), (2026, 1), (2025, 12)],
    );
    expect([for (final b in months.first.$2) b.id], ['b', 'c']);
  });
}
