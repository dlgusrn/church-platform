import 'dart:async';

import 'package:flutter/material.dart';

import 'page_merge.dart';

/// Fetch one extra row so an exact multiple of the page size needs no empty request.
class PagedList<T> extends StatefulWidget {
  const PagedList({
    super.key,
    required this.fetch,
    required this.item,
    required this.itemId,
    required this.empty,
    this.header = const SizedBox.shrink(),
    this.refreshHeader,
    this.refreshInterval,
    this.errorMessage = '목록을 불러오지 못했습니다.',
  });

  final Future<List<T>> Function(int offset, int limit) fetch;
  final Object Function(T value) itemId;
  final Widget Function(T value) item;
  final Widget empty, header;
  final Future<void> Function()? refreshHeader;
  final String errorMessage;
  final Duration? refreshInterval;

  @override
  State<PagedList<T>> createState() => _PagedListState<T>();
}

class _PagedListState<T> extends State<PagedList<T>> {
  static const size = 20;
  final items = <T>[];
  bool more = true, busy = false, failed = false;
  int generation = 0;
  Timer? _timer;
  bool _refreshing = false;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
    final interval = widget.refreshInterval;
    if (interval != null) {
      _timer = Timer.periodic(interval, (_) => _refreshVisible());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _refreshVisible() async {
    if (_refreshing ||
        busy ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused ||
        ModalRoute.isCurrentOf(context) == false ||
        !_atTop)
      return;
    _refreshing = true;
    final request = generation;
    try {
      final page = await widget.fetch(0, size + 1);
      if (!mounted ||
          request != generation ||
          !_atTop ||
          ModalRoute.isCurrentOf(context) == false)
        return;
      setState(() {
        more = appendPage(items..clear(), page, size, widget.itemId);
        failed = false;
      });
    } catch (_) {
      // Keep the current list on transient errors and retry on the next tick.
    } finally {
      _refreshing = false;
    }
  }

  bool get _atTop => _scroll.hasClients && _scroll.offset == 0;

  Future<void> _load({bool reset = false}) async {
    if (!mounted || (!reset && (busy || !more))) return;
    final request = ++generation;
    setState(() {
      busy = true;
      failed = false;
      if (reset) {
        items.clear();
        more = true;
      }
    });
    try {
      final page = await widget.fetch(items.length, size + 1);
      if (!mounted || request != generation) return;
      setState(() {
        more = appendPage(items, page, size, widget.itemId);
        busy = false;
      });
    } catch (_) {
      if (!mounted || request != generation) return;
      setState(() {
        busy = false;
        failed = true;
      });
    }
  }

  Widget _footer() {
    if (failed) {
      return Column(
        children: [
          Text(widget.errorMessage),
          TextButton(onPressed: () => _load(), child: const Text('다시 시도')),
        ],
      );
    }
    if (!busy) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !failed) _load();
      });
    }
    return const Center(child: CircularProgressIndicator());
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: () async {
      await Future.wait([
        _load(reset: true),
        if (widget.refreshHeader != null) widget.refreshHeader!(),
      ]);
    },
    child: ListView.builder(
      controller: widget.refreshInterval == null ? null : _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      itemCount: 1 + items.length + (more || items.isEmpty ? 1 : 0),
      itemBuilder: (_, index) {
        if (index == 0) return widget.header;
        if (index <= items.length) return widget.item(items[index - 1]);
        return more ? _footer() : widget.empty;
      },
    ),
  );
}
