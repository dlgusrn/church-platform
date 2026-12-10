import 'package:flutter/material.dart';

String noticeDateTime(DateTime date) {
  final value = date.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final hour = value.hour % 12;
  final period = value.hour < 12 ? 'AM' : 'PM';
  return '${value.year}.${two(value.month)}.${two(value.day)} $period ${two(hour == 0 ? 12 : hour)}:${two(value.minute)}';
}

Future<DateTime?> pickNoticeTime(BuildContext context, DateTime initial) async {
  final local = initial.toLocal();
  final date = await showDatePicker(
    context: context,
    initialDate: local,
    firstDate: DateTime(2000),
    lastDate: DateTime(2100, 12, 31),
  );
  if (!context.mounted || date == null) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(local),
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}
