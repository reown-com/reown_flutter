import 'dart:async';

import 'package:event/event.dart';
import 'package:reown_sign/models/sign_client_events.dart';

/// The `onSessionRequest` event. It broadcasts like any other [Event], and
/// also reports new subscribers, so that the engine can deliver the requests
/// that were waiting for one.
class SessionRequestEventNotifier extends Event<SessionRequestEvent> {
  SessionRequestEventNotifier({required this.onSubscribed});

  final void Function() onSubscribed;

  @override
  void subscribe(void Function(SessionRequestEvent) handler) {
    super.subscribe(handler);
    onSubscribed();
  }

  @override
  void subscribeStream(StreamSink sink) {
    super.subscribeStream(sink);
    onSubscribed();
  }
}
