import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/app_tokens.dart';
import '../domain/popup_notice_models.dart';

class PopupNoticeHost extends StatefulWidget {
  const PopupNoticeHost({super.key, required this.child, this.enabled = true});
  final bool enabled;
  final Widget child;
  @override
  State<PopupNoticeHost> createState() => _PopupNoticeHostState();
}

class _PopupNoticeHostState extends State<PopupNoticeHost> {
  bool _scheduled = false;
  @override
  void didUpdateWidget(PopupNoticeHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !oldWidget.enabled) _schedule();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  void _schedule() {
    if (!widget.enabled ||
        ModalRoute.isCurrentOf(context) == false ||
        _scheduled)
      return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted &&
          widget.enabled &&
          ModalRoute.of(context)?.isCurrent == true)
        _show();
    });
  }

  void _show() {
    final state = AppScope.of(context);
    final popup = state.pendingPopupNotice;
    if (popup == null) return;
    if (!popup.endsAt.isAfter(DateTime.now())) {
      state.consumePopup(popup);
      return;
    }
    if (!state.claimPendingPopup(popup)) return;
    showDialog<_PopupAction>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PopupDialog(popup: popup),
    ).then((action) async {
      if (action == _PopupAction.expired || action == _PopupAction.withdrawn) {
        state.expirePopup(popup, refresh: action == _PopupAction.expired);
      } else if (action == _PopupAction.today) {
        await state.dismissPopupForToday(popup);
      } else {
        state.dismissPopupForSession(popup);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    AppScope.of(context);
    return widget.child;
  }
}

enum _PopupAction { close, today, expired, withdrawn }

class _PopupDialog extends StatefulWidget {
  const _PopupDialog({required this.popup});
  final PopupNotice popup;

  @override
  State<_PopupDialog> createState() => _PopupDialogState();
}

class _PopupDialogState extends State<_PopupDialog> {
  bool _suppressToday = false;
  late final Timer _expiry;
  late final Timer _poll;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _expiry = Timer(widget.popup.endsAt.difference(DateTime.now()), _expire);
    _poll = Timer.periodic(const Duration(seconds: 10), (_) => _check());
  }

  Future<void> _check() async {
    if (_checking || WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused ||
        ModalRoute.isCurrentOf(context) == false) return;
    final state = AppScope.of(context);
    final popup = widget.popup;
    if (state.activeMembership?.church.id != popup.churchId) {
      _expire();
      return;
    }
    final repository = state.popupNoticeRepository;
    if (repository == null) return;
    _checking = true;
    try {
      final current = await repository.current(popup.churchId);
      if (current == null || !current.isActive || current.id != popup.id ||
          current.churchId != popup.churchId || current.updatedAt != popup.updatedAt ||
          current.endsAt != popup.endsAt) {
        _expire(current == null ? _PopupAction.withdrawn : _PopupAction.expired);
      }
    } catch (_) {
      // A network failure does not mean the notice was withdrawn.
    } finally {
      _checking = false;
    }
  }

  void _expire([_PopupAction action = _PopupAction.expired]) {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route, action);
    }
  }

  @override
  void dispose() {
    _poll.cancel();
    _expiry.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    titlePadding: const EdgeInsets.fromLTRB(
      AppSpacing.xl,
      AppSpacing.xl,
      AppSpacing.xl,
      0,
    ),
    contentPadding: const EdgeInsets.fromLTRB(
      AppSpacing.xl,
      AppSpacing.lg,
      AppSpacing.xl,
      0,
    ),
    title: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.popup.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: AppSpacing.md),
        const Divider(height: 1),
      ],
    ),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 420),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.popup.image != null)
              _PopupImage(path: widget.popup.image!.url),
            Text(
              widget.popup.content,
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(height: 1.6),
            ),
          ],
        ),
      ),
    ),
    actionsPadding: const EdgeInsets.fromLTRB(
      AppSpacing.md,
      AppSpacing.sm,
      AppSpacing.xl,
      AppSpacing.md,
    ),
    actions: [
      InkWell(
        borderRadius: AppRadii.control,
        onTap: () => setState(() => _suppressToday = !_suppressToday),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Checkbox(
              value: _suppressToday,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              onChanged: (value) =>
                  setState(() => _suppressToday = value ?? false),
            ),
            const Text('오늘 하루 보지 않기'),
          ],
        ),
      ),
      FilledButton(
        style: FilledButton.styleFrom(
          minimumSize: const Size(110, 50),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        ),
        onPressed: () => Navigator.pop(
          context,
          _suppressToday ? _PopupAction.today : _PopupAction.close,
        ),
        child: const Text('닫기'),
      ),
    ],
  );
}

class _PopupImage extends StatefulWidget {
  const _PopupImage({required this.path});
  final String path;
  @override
  State<_PopupImage> createState() => _PopupImageState();
}

class _PopupImageState extends State<_PopupImage> {
  Future<List<int>>? _bytes;
  @override
  Widget build(BuildContext context) {
    _bytes ??= AppScope.of(context).popupImageBytes(widget.path);
    return FutureBuilder<List<int>>(
      future: _bytes,
      builder: (_, s) => s.hasData
          ? Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: ClipRRect(
                borderRadius: AppRadii.control,
                child: Image.memory(
                  Uint8List.fromList(s.data!),
                  height: 180,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}
