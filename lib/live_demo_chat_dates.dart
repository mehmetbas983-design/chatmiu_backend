String chatMessageTime(DateTime time) {
  final local = time.toLocal();
  return '${_twoDigits(local.hour)}:${_twoDigits(local.minute)}';
}

String chatDayLabel(DateTime time, DateTime now) {
  final local = time.toLocal();
  final today = now.toLocal();
  if (sameChatDay(local, today)) return 'Bugün';
  final yesterday = DateTime(today.year, today.month, today.day - 1);
  if (sameChatDay(local, yesterday)) return 'Dün';
  return '${_twoDigits(local.day)}.${_twoDigits(local.month)}.${local.year}';
}

bool sameChatDay(DateTime a, DateTime b) {
  final left = a.toLocal();
  final right = b.toLocal();
  return left.year == right.year && left.month == right.month && left.day == right.day;
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');
