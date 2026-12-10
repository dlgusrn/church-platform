import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/app_scope.dart';
import '../domain/notice_models.dart';

class NoticeReads {
  static final _items = <String, ValueNotifier<bool?>>{};

  static ValueNotifier<bool?> status(
    String user,
    String church,
    String notice,
  ) {
    final key = 'notice.read.$user.$church.$notice';
    return _items.putIfAbsent(key, () {
      final read = ValueNotifier<bool?>(null);
      _restore(key, read);
      return read;
    });
  }

  static Future<void> _restore(String key, ValueNotifier<bool?> read) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      read.value ??= prefs.getBool(key) ?? false;
    } catch (_) {
      read.value ??= false;
    }
  }

  static Future<void> mark(String user, Notice notice) async {
    final read = status(user, notice.churchId, notice.id);
    if (read.value == true) return;
    read.value = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(
        'notice.read.$user.${notice.churchId}.${notice.id}',
        true,
      );
    } catch (_) {
      // Keep the in-memory state for this session.
    }
  }
}

class NoticeTitle extends StatelessWidget {
  const NoticeTitle(this.notice, {super.key, this.lines = 1, this.style});
  final Notice notice;
  final int lines;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final user = context
        .dependOnInheritedWidgetOfExactType<AppScope>()
        ?.notifier
        ?.currentUser
        ?.id;
    final title = Text(
      notice.title,
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (user == null) return title;
    return ValueListenableBuilder<bool?>(
      valueListenable: NoticeReads.status(user, notice.churchId, notice.id),
      builder: (_, read, child) => Row(
        children: [
          Flexible(child: child!),
          if (read == false)
            const Padding(
              padding: EdgeInsets.only(left: 7),
              child: Badge(
                backgroundColor: Color(0xffc52c38),
                label: Text(
                  'N',
                  semanticsLabel: '읽지 않은 공지',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
        ],
      ),
      child: title,
    );
  }
}
