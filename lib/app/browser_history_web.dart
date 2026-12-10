import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

void configureBrowserHistory() {
  // Install history entries on navigation, after a browser interaction.
  ui_web.urlStrategy = null;
}

class BrowserHistory extends NavigatorObserver {
  BrowserHistory() {
    web.window.history.replaceState(_state(0), '');
    web.window.addEventListener('popstate', _listener);
  }

  final _session = DateTime.now().microsecondsSinceEpoch.toString();
  final _stack = <({int id, Route<dynamic> route, bool tab})>[];
  final _entries = <int>[0];
  int _nextId = 0;
  int _position = 0;
  bool _moving = false;
  bool _handlingBack = false;
  bool _disposed = false;

  late final _listener = ((web.PopStateEvent event) {
    final state = event.state;
    if (state == null || !state.isA<JSString>()) return;
    final value = (state as JSString).toDart;
    if (!value.startsWith('$_session:')) return;
    final index = _entries.indexOf(int.tryParse(value.split(':').last) ?? -1);
    if (index >= 0) _visit(index);
  }).toJS;

  JSString _state(int id) => '$_session:$id'.toJS;

  void _push(Route<dynamic> route, {required bool tab}) {
    _stack.add((id: ++_nextId, route: route, tab: tab));
    _sync();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) _push(route, tab: false);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute == null || oldRoute == null) return;
    _stack.removeWhere((entry) => entry.route == oldRoute && entry.tab);
    final index = _stack.indexWhere((entry) => entry.route == oldRoute);
    if (index >= 0) {
      _stack[index] = (id: _stack[index].id, route: newRoute, tab: false);
    }
    _sync();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      didRemove(route, previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.removeWhere((entry) => entry.route == route);
    _sync();
  }

  void pushTab(Route<dynamic> route) => _push(route, tab: true);

  void popTab(Route<dynamic> route) {
    final index = _stack.lastIndexWhere(
      (entry) => entry.tab && entry.route == route,
    );
    if (index >= 0) _stack.removeAt(index);
    _sync();
  }

  void clearTabs(Route<dynamic> route) {
    _stack.removeWhere((entry) => entry.tab && entry.route == route);
    _sync();
  }

  List<int> get _active => [0, for (final entry in _stack) entry.id];

  void _sync() {
    if (_disposed || _moving || _handlingBack) return;
    final active = _active;
    var common = 0;
    while (common < _position &&
        common + 1 < active.length &&
        active[common + 1] == _entries[common + 1]) {
      common++;
    }
    if (common < _position) {
      _moving = true;
      web.window.history.go(common - _position);
      return;
    }
    for (final id in active.skip(_position + 1)) {
      web.window.history.pushState(_state(id), '');
      _entries.removeRange(_position + 1, _entries.length);
      _entries.add(id);
      _position++;
    }
  }

  Future<void> _visit(int index) async {
    _position = index;
    if (_moving || _handlingBack) {
      _moving = false;
      _sync();
      return;
    }
    final destination = _active.indexOf(_entries[index]);
    _handlingBack = true;
    try {
      while (destination >= 0 && _stack.length > destination) {
        final count = _stack.length;
        await navigator?.maybePop();
        if (_stack.length >= count) break;
      }
    } finally {
      _handlingBack = false;
      _sync();
    }
  }

  void dispose() {
    _disposed = true;
    web.window.removeEventListener('popstate', _listener);
  }
}
