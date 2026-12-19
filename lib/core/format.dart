import 'package:intl/intl.dart';

/// Convierte una fecha del servidor (`YYYY-MM-DD HH:MM:SS`) a DateTime local.
DateTime? parseServerDate(String? raw) {
  final value = (raw ?? '').trim();
  if (value.isEmpty) return null;
  return DateTime.tryParse(value.replaceFirst(' ', 'T'));
}

String formatDate(String? raw, {bool withTime = false}) {
  final date = parseServerDate(raw);
  if (date == null) return 'Sin fecha';
  final text = DateFormat('d MMM yyyy', 'es_MX').format(date);
  return withTime ? '$text · ${DateFormat('HH:mm').format(date)}' : text;
}

String formatShortDate(String? raw) {
  final date = parseServerDate(raw);
  if (date == null) return '—';
  return DateFormat('d MMM', 'es_MX').format(date);
}

String formatClock(DateTime? date) {
  if (date == null) return '—';
  return DateFormat('HH:mm').format(date);
}

String formatLongToday() {
  final text = DateFormat("EEEE d 'de' MMMM", 'es_MX').format(DateTime.now());
  return text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';
}

String relativeTime(String? raw) {
  final date = parseServerDate(raw);
  if (date == null) return '';

  final diff = DateTime.now().difference(date);
  if (diff.inMinutes < 1) return 'hace un momento';
  if (diff.inMinutes < 60) return 'hace ${diff.inMinutes} min';
  if (diff.inHours < 24) return 'hace ${diff.inHours} h';
  if (diff.inDays < 7) return 'hace ${diff.inDays} d';
  return formatDate(raw);
}

String dueLabel(String? raw) {
  final date = parseServerDate(raw);
  if (date == null) return 'Sin fecha';

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(date.year, date.month, date.day);
  final diff = day.difference(today).inDays;

  if (diff == 0) return 'Vence hoy';
  if (diff == 1) return 'Vence mañana';
  if (diff > 1) return 'Vence en $diff días';
  if (diff == -1) return 'Venció ayer';
  return 'Venció hace ${-diff} días';
}

bool isOverdue(String? raw) {
  final date = parseServerDate(raw);
  if (date == null) return false;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(date.year, date.month, date.day);
  return day.isBefore(today);
}

String initialsOf(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return 'SR';
  String firstLetter(String value) => value.substring(0, 1).toUpperCase();
  if (parts.length == 1) return firstLetter(parts.first);
  return firstLetter(parts.first) + firstLetter(parts[1]);
}

String firstNameOf(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  return parts.isEmpty ? name : parts.first;
}

String fileSizeLabel(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
