import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:reown_core/pairing/utils/json_rpc_utils.dart';
import 'package:reown_core/reown_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shared/shared_test_utils.dart';
import 'shared/shared_test_utils.mocks.dart';

const _topic =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _method = MethodConstants.WC_SESSION_REQUEST;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  mockPackageInfo();
  mockConnectivity();

  final started = <IReownCore>[];

  /// Starts a core without a relay. Calling it again reads what the previous
  /// one stored, like an app restart.
  Future<IReownCore> startCore() async {
    final socketHandler = MockWebSocketHandler();
    when(socketHandler.setup(url: anyNamed('url'))).thenAnswer((_) async {});
    when(socketHandler.close()).thenAnswer((_) async {});
    when(socketHandler.connect()).thenThrow(
      const ReownCoreError(code: -1, message: 'No relay in this test'),
    );
    final core = ReownCore(
      projectId: 'abc',
      httpClient: getHttpWrapper(),
      webSocketHandler: socketHandler,
    );
    await core.start();
    started.add(core);
    return core;
  }

  /// Registers [handler] for session requests and returns the ids it gets.
  List<int> handleRequests(
    IReownCore core, [
    FutureOr<void> Function(JsonRpcRequest)? handler,
  ]) {
    final received = <int>[];
    core.pairing.register(
      method: _method,
      function:
          (
            String topic,
            JsonRpcRequest request, [
            String? attestation,
            TransportType transportType = TransportType.relay,
          ]) async {
            received.add(request.id);
            await handler?.call(request);
          },
      type: ProtocolType.sign,
    );
    return received;
  }

  Future<String> requestEnvelope(IReownCore core, {int id = 1}) async {
    final message = await core.crypto.encode(
      _topic,
      JsonRpcUtils.formatJsonRpcRequest(_method, {}, id: id),
      options: EncodeOptions(type: EncodeOptions.TYPE_2),
    );
    return message!;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  tearDown(() async {
    for (final core in started) {
      await core.relayClient.disconnect();
      await core.connectivity.dispose();
    }
    started.clear();
  });

  group('link mode messages', () {
    test('the same message is processed once', () async {
      final core = await startCore();
      final received = handleRequests(core);
      int events = 0;
      core.relayClient.onLinkModeMessage.subscribe((_) => events++);
      final message = await requestEnvelope(core);

      await core.relayClient.handleLinkModeMessage(_topic, message);
      await pumpEventQueue();
      await core.relayClient.handleLinkModeMessage(_topic, message);
      await pumpEventQueue();

      expect(received, [1]);
      expect(events, 1);
    });

    test('different messages on a topic are all processed', () async {
      final core = await startCore();
      final received = handleRequests(core);

      for (final id in [1, 2]) {
        final message = await requestEnvelope(core, id: id);
        await core.relayClient.handleLinkModeMessage(_topic, message);
      }
      await pumpEventQueue();

      expect(received, [1, 2]);
    });

    test('a message arriving again while it is processed is ignored', () async {
      final core = await startCore();
      final processing = Completer<void>();
      final received = handleRequests(core, (_) => processing.future);
      final message = await requestEnvelope(core);

      final first = core.relayClient.handleLinkModeMessage(_topic, message);
      final second = core.relayClient.handleLinkModeMessage(_topic, message);
      await pumpEventQueue();
      processing.complete();
      await Future.wait([first, second]);

      expect(received, [1]);
    });

    test('a processed message is ignored after a restart', () async {
      final core = await startCore();
      final received = handleRequests(core);
      final message = await requestEnvelope(core);
      await core.relayClient.handleLinkModeMessage(_topic, message);
      await pumpEventQueue();
      expect(received, [1]);

      final restarted = await startCore();
      final receivedAgain = handleRequests(restarted);
      await restarted.relayClient.handleLinkModeMessage(_topic, message);
      await pumpEventQueue();

      expect(receivedAgain, isEmpty);
    });

    test('a request answered by a handler still running is ignored after a '
        'restart', () async {
      final core = await startCore();
      final received = handleRequests(core, (request) async {
        await core.pairing.sendResult(request.id, _topic, _method, 'ok');
        // The app is closed before the handler returns
        await Completer<void>().future;
      });
      final message = await requestEnvelope(core);
      core.pairing.dispatchEnvelope(topic: _topic, envelope: message);
      await pumpEventQueue();
      expect(received, [1]);

      final restarted = await startCore();
      final receivedAgain = handleRequests(restarted);
      await restarted.relayClient.handleLinkModeMessage(_topic, message);
      await pumpEventQueue();

      expect(receivedAgain, isEmpty);
    });

    test('a message is not lost if the app is closed before its handler '
        'saved it', () async {
      final core = await startCore();
      final received = handleRequests(core, (_) => Completer<void>().future);
      final message = await requestEnvelope(core);
      core.pairing.dispatchEnvelope(topic: _topic, envelope: message);
      await pumpEventQueue();
      expect(received, [1]);

      final restarted = await startCore();
      final receivedAgain = handleRequests(restarted);
      await restarted.relayClient.handleLinkModeMessage(_topic, message);
      await pumpEventQueue();

      expect(receivedAgain, [1]);
    });

    test('a message whose handler fails can arrive again', () async {
      final core = await startCore();
      bool fail = true;
      final received = handleRequests(core, (_) {
        if (fail) throw StateError('Could not save the request');
      });
      final message = await requestEnvelope(core);

      await expectLater(
        core.relayClient.handleLinkModeMessage(_topic, message),
        throwsStateError,
      );
      fail = false;
      await core.relayClient.handleLinkModeMessage(_topic, message);
      await core.relayClient.handleLinkModeMessage(_topic, message);

      expect(received, [1, 1]);
    });

    test('a request whose answer could not open the link can arrive '
        'again', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      bool canOpen = false;
      messenger.setMockMethodCallHandler(channel, (_) async => canOpen);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final core = await startCore();
      final received = handleRequests(
        core,
        (request) => core.pairing.sendResult(
          request.id,
          _topic,
          _method,
          'ok',
          appLink: 'https://example.com/dapp',
        ),
      );
      final message = await requestEnvelope(core);

      await core.relayClient.handleLinkModeMessage(_topic, message);
      expect(received, [1]);
      canOpen = true;
      await core.relayClient.handleLinkModeMessage(_topic, message);
      await core.relayClient.handleLinkModeMessage(_topic, message);

      expect(received, [1, 1]);
    });

    test('a message that could not be decoded can arrive again', () async {
      final core = await startCore();
      final received = handleRequests(core);
      final symKey = core.crypto.getUtils().generateRandomBytes32();
      final topic = await core.crypto.setSymKey(symKey);
      final message = await core.crypto.encode(
        topic,
        JsonRpcUtils.formatJsonRpcRequest(_method, {}, id: 1),
      );
      await core.crypto.deleteSymKey(topic);

      await core.relayClient.handleLinkModeMessage(topic, message!);
      await pumpEventQueue();
      expect(received, isEmpty);

      await core.crypto.setSymKey(symKey);
      await core.relayClient.handleLinkModeMessage(topic, message);
      await core.relayClient.handleLinkModeMessage(topic, message);
      await pumpEventQueue();

      expect(received, [1]);
    });

    test('a response arriving twice completes its request once', () async {
      final core = await startCore();
      final response = core.pairing.sendRequest(
        _topic,
        _method,
        {},
        id: 7,
        appLink: 'https://example.com/wallet',
        openUrl: false,
      );
      await pumpEventQueue();
      final message = await core.crypto.encode(
        _topic,
        JsonRpcUtils.formatJsonRpcResponse(7, 'signature'),
        options: EncodeOptions(type: EncodeOptions.TYPE_2),
      );

      await core.relayClient.handleLinkModeMessage(_topic, message!);
      await core.relayClient.handleLinkModeMessage(_topic, message);
      await pumpEventQueue();

      expect(await response, 'signature');
    });

    test('records are deleted when the topic is unsubscribed', () async {
      final core = await startCore();
      final received = handleRequests(core);
      final message = await requestEnvelope(core);

      await core.relayClient.handleLinkModeMessage(_topic, message);
      await core.relayClient.unsubscribe(topic: _topic);
      await core.relayClient.handleLinkModeMessage(_topic, message);
      await pumpEventQueue();

      expect(received, [1, 1]);
    });
  });
}
