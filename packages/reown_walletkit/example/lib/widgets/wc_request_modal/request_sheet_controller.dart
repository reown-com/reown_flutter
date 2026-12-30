import 'dart:async';

import 'package:flutter/material.dart';

enum RequestSheetStatus { idle, approving, rejecting, closed }

/// Keeps a request sheet open from the user's decision until the answer has
/// been sent.
///
/// The sheet reports the decision with [approve] / [reject] and shows a loader
/// while [isSending]. Whoever answers the request calls [close] when done.
class RequestSheetController<T> extends ChangeNotifier {
  RequestSheetController({this.maxSendingTime = const Duration(seconds: 60)});

  /// Upper bound for the loading state. If the answer is still not sent by
  /// then the sheet closes anyway, so the user is never locked in it.
  final Duration maxSendingTime;

  final Completer<T?> _decision = Completer<T?>();
  Timer? _timer;

  RequestSheetStatus _status = RequestSheetStatus.idle;
  RequestSheetStatus get status => _status;

  bool get isSending =>
      _status == RequestSheetStatus.approving ||
      _status == RequestSheetStatus.rejecting;

  /// The approved value, or null when the user rejected.
  Future<T?> get decision => _decision.future;

  void approve(T value) => _decide(RequestSheetStatus.approving, value);

  /// [value] is only needed when a rejection still carries an answer, like
  /// the per-command responses of a Kadena quicksign.
  void reject([T? value]) => _decide(RequestSheetStatus.rejecting, value);

  void _decide(RequestSheetStatus status, T? value) {
    // Only the first tap counts.
    if (_status != RequestSheetStatus.idle) return;
    _status = status;
    _timer = Timer(maxSendingTime, close);
    _decision.complete(value);
    notifyListeners();
  }

  /// Closes the sheet. Safe to call more than once.
  void close() {
    if (_status == RequestSheetStatus.closed) return;
    _status = RequestSheetStatus.closed;
    _timer?.cancel();
    if (!_decision.isCompleted) _decision.complete(null);
    notifyListeners();
  }
}

/// Rebuilds a request sheet with its [controller] and removes the sheet's
/// route once the controller is closed.
class RequestSheetScope extends StatefulWidget {
  const RequestSheetScope({
    super.key,
    required this.controller,
    required this.builder,
  });

  final RequestSheetController<Object?> controller;
  final Widget Function(BuildContext context, RequestSheetStatus status)
      builder;

  @override
  State<RequestSheetScope> createState() => _RequestSheetScopeState();
}

class _RequestSheetScopeState extends State<RequestSheetScope> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onStatusChanged);
    if (widget.controller.status == RequestSheetStatus.closed) {
      // Closed while it was still queued.
      WidgetsBinding.instance.addPostFrameCallback((_) => _onStatusChanged());
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onStatusChanged);
    super.dispose();
  }

  void _onStatusChanged() {
    if (!mounted) return;
    if (widget.controller.status != RequestSheetStatus.closed) {
      setState(() {});
      return;
    }
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    if (route.isCurrent) {
      Navigator.of(context).pop();
    } else {
      // Something was pushed on top: remove this sheet, not that route.
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    // The system back gesture counts as a rejection, and does nothing while
    // the answer is being sent.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.controller.reject();
      },
      child: widget.builder(context, widget.controller.status),
    );
  }
}
