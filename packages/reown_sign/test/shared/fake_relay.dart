import 'dart:convert';

import 'package:reown_core/relay_client/websocket/i_websocket_handler.dart';
// ignore: depend_on_referenced_packages
import 'package:stream_channel/stream_channel.dart';

/// In-memory relay. It acknowledges every call, records the published
/// messages, and delivers the [mailbox] of a topic when it is subscribed.
class FakeRelay implements IWebSocketHandler {
  /// Encrypted messages waiting for a subscription, by topic.
  final Map<String, List<String>> mailbox = {};

  /// Params of the received `irn_publish` calls.
  final List<Map<String, dynamic>> published = [];

  StreamChannelController<String>? _controller;
  int _nextId = 1;

  @override
  String? url;

  @override
  int? closeCode;

  @override
  String? closeReason;

  @override
  StreamChannel<String>? get channel => _controller?.foreign;

  @override
  Future<void> setup({required String url}) async => this.url = url;

  @override
  Future<void> connect() async {
    _controller = StreamChannelController<String>();
    _controller!.local.stream.listen(_onMessage);
  }

  @override
  Future<void> close() async {
    await _controller?.local.sink.close();
    _controller = null;
  }

  void send(String topic, String message) {
    _add({
      'id': _nextId++,
      'jsonrpc': '2.0',
      'method': 'irn_subscription',
      'params': {
        'id': 'subscription-$topic',
        'data': {'topic': topic, 'message': message, 'attestation': ''},
      },
    });
  }

  void _onMessage(String raw) {
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final method = data['method'];
    if (method == null) return;

    final params = Map<String, dynamic>.from(data['params'] as Map);
    if (method == 'irn_publish') published.add(params);

    final topic = params['topic'];
    _add({
      'id': data['id'],
      'jsonrpc': '2.0',
      'result': method == 'irn_subscribe' ? 'subscription-$topic' : true,
    });
    if (method == 'irn_subscribe') {
      for (final message in mailbox.remove(topic) ?? const <String>[]) {
        send(topic, message);
      }
    }
  }

  void _add(Map<String, dynamic> message) =>
      _controller?.local.sink.add(jsonEncode(message));
}
