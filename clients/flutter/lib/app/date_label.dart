/// Human-friendly day marker shown between chat messages.
String dateDividerLabel(DateTime when, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  final day = DateTime(when.year, when.month, when.day);
  final today = DateTime(ref.year, ref.month, ref.day);
  if (day == today) return '今天';
  if (day == DateTime(today.year, today.month, today.day - 1)) return '昨天';
  if (day.year == today.year) return '${day.month}月${day.day}日';
  return '${day.year}年${day.month}月${day.day}日';
}
