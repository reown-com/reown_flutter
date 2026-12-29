import 'dart:async';

import 'package:event/event.dart';
import 'package:reown_core/i_core_impl.dart';
import 'package:reown_core/pairing/utils/json_rpc_utils.dart';
import 'package:reown_core/relay_client/i_message_tracker.dart';
import 'package:reown_core/relay_client/i_relay_client.dart';
import 'package:reown_core/relay_client/json_rpc_2/src/parameters.dart';
import 'package:reown_core/relay_client/json_rpc_2/src/peer.dart';
import 'package:reown_core/relay_client/websocket/i_websocket_handler.dart';
import 'package:reown_core/relay_client/relay_client_models.dart';
import 'package:reown_core/relay_client/websocket/websocket_handler.dart';
import 'package:reown_core/store/i_generic_store.dart';
import 'package:reown_core/utils/utils.dart';

import 'package:reown_core/models/basic_models.dart';
import 'package:reown_core/utils/constants.dart';
import 'package:reown_core/utils/errors.dart';
import 'package:reown_core/version.dart';

class RelayClient implements IRelayClient {
  static const IRN_PUBLISH = 'publish';
  static const IRN_SUBSCRIPTION = 'subscription';
  static const IRN_SUBSCRIBE = 'subscribe';
  static const IRN_UNSUBSCRIBE = 'unsubscribe';
  static const WC_PROPOSE_SESSION = 'proposeSession';
  static const WC_APPROVE_SESSION = 'approveSession';

  /// Events ///
  /// Relay Client

  @override
  final Event<EventArgs> onRelayClientConnect = Event();

  @override
  final Event<EventArgs> onRelayClientDisconnect = Event();

  @override
  final Event<ErrorEvent> onRelayClientError = Event<ErrorEvent>();

  @override
  final Event<MessageEvent> onRelayClientMessage = Event<MessageEvent>();

  @override
  final Event<MessageEvent> onLinkModeMessage = Event<MessageEvent>();

  /// Subscriptions
  @override
  final Event<SubscriptionEvent> onSubscriptionCreated =
      Event<SubscriptionEvent>();

  @override
  final Event<SubscriptionDeletionEvent> onSubscriptionDeleted =
      Event<SubscriptionDeletionEvent>();

  @override
  final Event<EventArgs> onSubscriptionResubscribed = Event();

  @override
  final Event<EventArgs> onSubscriptionSync = Event();

  @override
  bool get isConnected => jsonRPC != null && !jsonRPC!.isClosed;

  bool get _relayIsClosed => jsonRPC != null && jsonRPC!.isClosed;

  bool _initialized = false;
  bool _active = true;
  bool _connecting = false;
  Future _connectingFuture = Future.value();
  bool _handledClose = false;

  // late WebSocketChannel socket;
  // IWebSocketHandler? socket;
  Peer? jsonRPC;

  /// Stores all the subs that haven't been completed
  Map<String, Future<dynamic>> pendingSubscriptions = {};

  /// Link mode messages being processed, not recorded yet
  final Set<String> _linkModeMessagesInProgress = {};

  IMessageTracker messageTracker;
  IGenericStore<String> topicMap;
  final IWebSocketHandler socketHandler;

  IReownCore core;

  bool _subscribedToHeartbeat = false;

  RelayClient({
    required this.core,
    required this.messageTracker,
    required this.topicMap,
    IWebSocketHandler? socketHandler,
  }) : socketHandler = socketHandler ?? WebSocketHandler();

  @override
  Future<void> init() async {
    if (_initialized) {
      return;
    }

    await messageTracker.init();
    await topicMap.init();

    // Setup the json RPC server
    await _connect();
    _subscribeToHeartbeat();

    _initialized = true;
  }

  @override
  Future<void> publish({
    required String topic,
    required String message,
    required PublishOptions options,
  }) async {
    _checkInitialized();

    final Map<String, dynamic> parameters = {
      'topic': topic,
      'message': message,
      ...options.toMap(),
    };

    core.logger.d('[$runtimeType] publish topic: $topic, $parameters');

    try {
      await messageTracker.recordMessageEvent(topic, message);
      final _ = await _sendJsonRpcRequest(
        id: JsonRpcUtils.payloadId(entropy: 6),
        method: _buildIRNMethod(IRN_PUBLISH),
        parameters: parameters,
      );
    } catch (e, s) {
      core.logger.e('[$runtimeType], publish: $e', stackTrace: s);
      onRelayClientError.broadcast(ErrorEvent(e));
    }
  }

  @override
  Future<void> publishPayload({
    required Map<String, dynamic> payload,
    required PublishOptions options,
  }) async {
    _checkInitialized();

    final Map<String, dynamic> parameters = {...payload, ...options.toMap()};
    core.logger.d('[$runtimeType] publishPayload, $parameters');

    try {
      if (options.publishMethod == RelayClient.WC_PROPOSE_SESSION) {
        final topic = payload['pairingTopic'];
        final message = payload['sessionProposal'];
        await messageTracker.recordMessageEvent(topic, message);
      } else {
        final topic = payload['sessionTopic'];
        final message = payload['sessionProposalResponse'];
        await messageTracker.recordMessageEvent(topic, message);
      }
      final _ = await _sendJsonRpcRequest(
        id: JsonRpcUtils.payloadId(entropy: 6),
        method: _buildWCMethod(options.publishMethod!),
        parameters: parameters,
      );
    } catch (e, s) {
      core.logger.e('[$runtimeType], publishPayload: $e, $s');
      onRelayClientError.broadcast(ErrorEvent(e));
    }
  }

  @override
  Future<String> subscribe({required SubscribeOptions options}) async {
    _checkInitialized();

    final topic = options.topic;
    core.logger.i('[$runtimeType] subscribe, $topic');
    pendingSubscriptions[topic] = _onSubscribe(options);

    return await pendingSubscriptions[topic];
  }

  @override
  Future<void> unsubscribe({required String topic}) async {
    _checkInitialized();

    core.logger.i('[$runtimeType] unsubscribe, $topic');

    String id = topicMap.get(topic) ?? '';

    try {
      await _sendJsonRpcRequest(
        id: JsonRpcUtils.payloadId(entropy: 6),
        method: _buildIRNMethod(IRN_UNSUBSCRIBE),
        parameters: {'topic': topic, 'id': id},
      );
    } catch (e, s) {
      core.logger.e('[$runtimeType], unsubscribe: $e', stackTrace: s);
      onRelayClientError.broadcast(ErrorEvent(e));
    }

    // Remove the subscription
    pendingSubscriptions.remove(topic);
    await topicMap.delete(topic);

    // Delete all the messages
    await messageTracker.delete(topic);
  }

  @override
  Future<void> connect({String? relayUrl}) async {
    _checkInitialized();

    core.logger.i('[$runtimeType]: Connecting to relay');

    await _connect(relayUrl: relayUrl);
  }

  @override
  Future<void> disconnect() async {
    _checkInitialized();

    core.logger.i('[$runtimeType]: Disconnecting from relay');

    await _disconnect();
  }

  /// PRIVATE FUNCTIONS ///

  Future<void> _connect({String? relayUrl}) async {
    core.logger.d(
      '[$runtimeType]: _connect $relayUrl, isConnected: $isConnected',
    );
    if (isConnected) {
      return;
    }

    // Only one connection attempt at a time: concurrent callers (relay close
    // handler, heartbeat, app resume, connectivity) join the attempt in flight
    // instead of tearing its socket down.
    if (_connecting) {
      core.logger.d('[$runtimeType]: _connect already in progress, waiting');
      try {
        await _connectingFuture;
      } catch (_) {
        // The attempt in flight already reported its error
      }
      return;
    }

    _connecting = true;
    final attempt = Completer<void>();
    _connectingFuture = attempt.future;
    // Nobody may be waiting on the attempt, don't let its error go unhandled
    _connectingFuture.catchError((_) {});

    core.relayUrl = relayUrl ?? core.relayUrl;
    core.logger.i('[$runtimeType] Connecting to relay url ${core.relayUrl}');

    try {
      // If we have tried connecting to the relay before, disconnect
      if (_active) {
        await _disconnect();
      }
      // Connect, then start the heartbeat
      await _createJsonRPCProvider();
      attempt.complete();
    } on TimeoutException catch (e, s) {
      core.logger.e('[$runtimeType], _connect timeout: $e', stackTrace: s);
      attempt.completeError(e, s);
      onRelayClientError.broadcast(ErrorEvent('Connection to relay timeout'));
    } catch (e, s) {
      core.logger.e('[$runtimeType], _connect error: $e', stackTrace: s);
      attempt.completeError(e, s);
      onRelayClientError.broadcast(ErrorEvent(e));
    } finally {
      _connecting = false;
      // Keep the heartbeat running after a failed attempt too: it retries the
      // connection while the relay client is still meant to be active.
      if (_active) {
        _subscribeToHeartbeat();
      }
    }
  }

  Future<void> _disconnect() async {
    core.logger.d('[$runtimeType]: _disconnecting from relay');
    _active = false;

    final bool shouldBroadcastDisonnect = isConnected;

    await jsonRPC?.close();
    jsonRPC = null;
    await socketHandler.close();
    _unsubscribeToHeartbeat();

    if (shouldBroadcastDisonnect) {
      onRelayClientDisconnect.broadcast();
    }
  }

  Future<void> _createJsonRPCProvider() async {
    _active = true;
    final signedJWT = await core.crypto.signJWT(core.relayUrl);
    core.logger.d('[$runtimeType]: Signed JWT: $signedJWT');
    final url = ReownCoreUtils.formatRelayRpcUrl(
      protocol: ReownConstants.CORE_PROTOCOL,
      version: ReownConstants.CORE_VERSION,
      sdkVersion: packageVersion,
      relayUrl: core.relayUrl,
      auth: signedJWT,
      projectId: core.projectId,
      packageName: (await ReownCoreUtils.getPackageName()),
    );

    if (jsonRPC != null) {
      await jsonRPC!.close();
      jsonRPC = null;
    }

    core.logger.d('[$runtimeType]: Initializing WebSocket with $url');
    await socketHandler.setup(url: url);
    await socketHandler.connect();

    final channel = socketHandler.channel;
    if (channel == null) {
      throw const ReownCoreError(
        code: -1,
        message: 'WebSocket channel is null after connect',
      );
    }
    jsonRPC = Peer(channel, logCallback: _handleJsonRpcLog);

    jsonRPC!.registerMethod(
      _buildIRNMethod(IRN_SUBSCRIPTION),
      _handleSubscription,
    );
    jsonRPC!.registerMethod(_buildIRNMethod(IRN_SUBSCRIBE), _handleSubscribe);
    jsonRPC!.registerMethod(
      _buildIRNMethod(IRN_UNSUBSCRIBE),
      _handleUnsubscribe,
    );

    if (jsonRPC!.isClosed) {
      throw const ReownCoreError(code: 0, message: 'WebSocket closed');
    }

    jsonRPC!.listen();

    // When jsonRPC closes, emit the event
    _handledClose = false;
    jsonRPC!.done.then((value) {
      _handleRelayClose(socketHandler.closeCode, socketHandler.closeReason);
    });

    onRelayClientConnect.broadcast();
    core.logger.i('[$runtimeType]: Connected to relay ${core.relayUrl}');
  }

  Future<void> _handleRelayClose(int? code, String? reason) async {
    if (_handledClose) {
      core.logger.d('[$runtimeType]: Relay close already handled');
      return;
    }
    _handledClose = true;

    core.logger.d(
      '[$runtimeType]: Handling relay close, code: $code, reason: $reason',
    );
    // If the relay isn't active (Disconnected manually), don't do anything
    if (!_active) {
      return;
    }

    // If the code requires reconnect, do so
    final reconnectCodes = [1001, 4008, 4010, 1002, 1005, 10002];
    if (code != null) {
      if (reconnectCodes.contains(code)) {
        await _connect();
      } else {
        await disconnect();
        final errorReason = code == 3000
            ? reason ?? WebSocketErrors.INVALID_PROJECT_ID_OR_JWT
            : '';
        onRelayClientError.broadcast(
          ErrorEvent(ReownCoreError(code: code, message: errorReason)),
        );
        core.logger.e('[$runtimeType], _handleRelayClose: $core, $errorReason');
      }
    }
  }

  void _subscribeToHeartbeat() {
    if (!_subscribedToHeartbeat) {
      core.heartbeat.onPulse.subscribe(_heartbeatSubscription);
      _subscribedToHeartbeat = true;
    }
  }

  void _unsubscribeToHeartbeat() {
    core.heartbeat.onPulse.unsubscribe(_heartbeatSubscription);
    _subscribedToHeartbeat = false;
  }

  void _heartbeatSubscription(EventArgs? args) async {
    if (_relayIsClosed) {
      await _handleRelayClose(10002, null);
    } else if (_active && !_connecting && jsonRPC == null) {
      // A previous connection attempt failed (e.g. no network while the app
      // was in the background): retry it.
      core.logger.d('[$runtimeType]: Retrying relay connection');
      await _connect();
    }
  }

  String _buildIRNMethod(String method) {
    return '${ReownConstants.RELAYER_DEFAULT_PROTOCOL}_$method';
  }

  String _buildWCMethod(String method) {
    return '${ReownConstants.RELAYER_WC_PROTOCOL}_$method';
  }

  // This method could be placed directly into pairings API but it's place here for consistency with onRelayClientMessage
  @override
  Future<bool> handleLinkModeMessage(String topic, String message) async {
    core.logger.d('[$runtimeType]: handleLinkModeMessage: $topic, $message');

    // if client calls dispatchEnvelope with the same message more than once we do nothing.
    final recorded = messageTracker.messageIsRecorded(topic, message);
    if (recorded) return true;

    final messageKey = '$topic:$message';
    if (!_linkModeMessagesInProgress.add(messageKey)) return true;

    try {
      // Broadcast the message
      final event = MessageEvent(
        topic,
        message,
        DateTime.now().millisecondsSinceEpoch,
        null,
        TransportType.linkMode,
      );
      final delivered = onLinkModeMessage.broadcast(event);

      // Unlike a relay message, record it after it's processed: if the app is
      // closed before the request is saved, the link can deliver it again.
      if (await (event.processed ?? Future.value(delivered))) {
        await messageTracker.recordMessageEvent(topic, message);
      }
    } finally {
      _linkModeMessagesInProgress.remove(messageKey);
    }
    return true;
  }

  /// JSON RPC MESSAGE HANDLERS

  Future<bool> handlePublish(
    String topic,
    String message, [
    String? attestation,
  ]) async {
    core.logger.d('[$runtimeType]: Handling Publish Message: $topic, $message');
    // If we want to ignore the message, stop
    if (await _shouldIgnoreMessageEvent(topic, message)) {
      core.logger.d('[$runtimeType]: Ignoring Message: $topic, $message');
      return false;
    }

    // Record a message event
    await messageTracker.recordMessageEvent(topic, message);

    // Broadcast the message
    onRelayClientMessage.broadcast(
      MessageEvent(
        topic,
        message,
        DateTime.now().millisecondsSinceEpoch,
        attestation,
        TransportType.relay,
      ),
    );
    return true;
  }

  /// Handles JSON-RPC logging from the underlying Peer, Client, and Server classes.
  /// This centralizes all JSON-RPC logging in the relay client for better control.
  void _handleJsonRpcLog(
    String level,
    String message, [
    Object? error,
    StackTrace? stackTrace,
  ]) {
    final prefix = '[JSON-RPC]';

    switch (level.toLowerCase()) {
      case 'debug':
        core.logger.d('$prefix $message');
        break;
      case 'error':
        core.logger.e('$prefix $message', error: error, stackTrace: stackTrace);
        break;
      default:
        core.logger.i('$prefix $message');
        break;
    }
  }

  Future<bool> _handleSubscription(Parameters params) async {
    core.logger.d('[$runtimeType] _handleSubscription ${params.asMap}');
    String topic = params['data']['topic'].value;
    String message = params['data']['message'].value;
    String? attestation = params['data']['attestation'].valueOr(null);
    return await handlePublish(topic, message, attestation);
  }

  int _handleSubscribe(Parameters params) {
    return params.hashCode;
  }

  void _handleUnsubscribe(Parameters params) {
    core.logger.d('[$runtimeType]: handle unsubscribe $params');
  }

  /// MESSAGE HANDLING

  Future<bool> _shouldIgnoreMessageEvent(String topic, String message) async {
    if (!await _isSubscribed(topic)) return true;
    return messageTracker.messageIsRecorded(topic, message);
  }

  /// SUBSCRIPTION HANDLING

  Future<dynamic> _sendJsonRpcRequest({
    required String method,
    int? id,
    dynamic parameters,
  }) async {
    if (!isConnected) {
      if (_connecting) {
        // A connection is being established, wait for it
        try {
          await _connectingFuture;
        } catch (_) {
          // The attempt in flight already reported its error, the connection
          // check below throws a uniform one for this request
        }
      } else if (_active) {
        // Not connected but should be, try to (re)connect
        await connect();
      } else {
        return null;
      }
    }
    final rpc = jsonRPC;
    if (rpc == null || rpc.isClosed) {
      throw const ReownCoreError(code: -1, message: 'Relay is not connected');
    }
    return await rpc.sendRequest(method, parameters, id);
  }

  Future<String> _onSubscribe(SubscribeOptions options) async {
    String? requestId;
    final topic = options.topic;
    final transportType = options.transportType;

    // Sign 2.5
    if (options.skipSubscribe) {
      final subId = '$topic${await core.crypto.getClientId()}';
      requestId = core.crypto.getUtils().hashMessage(subId);
      await topicMap.set(topic, requestId);
      pendingSubscriptions.remove(topic);

      core.logger.t(
        '[$runtimeType] skipSubscribe, topic: $topic, requestId: $requestId',
      );

      return requestId;
    }

    try {
      if (transportType == TransportType.relay) {
        requestId = await _sendJsonRpcRequest(
          id: JsonRpcUtils.payloadId(entropy: 6),
          method: _buildIRNMethod(IRN_SUBSCRIBE),
          parameters: {'topic': topic},
        );
      }
    } catch (e, s) {
      core.logger.e(
        '[$runtimeType], _onSubscribe: Topic, $topic, Error: $e',
        stackTrace: s,
      );
      onRelayClientError.broadcast(ErrorEvent(e));
    }

    if (requestId == null) {
      return '';
    }

    await topicMap.set(topic, requestId.toString());
    pendingSubscriptions.remove(topic);

    core.logger.t(
      '[$runtimeType], _onSubscribe, topic: $topic, requestId: $requestId',
    );

    return requestId;
  }

  Future<bool> _isSubscribed(String topic) async {
    if (topicMap.has(topic)) {
      return true;
    }

    if (pendingSubscriptions.containsKey(topic)) {
      await pendingSubscriptions[topic];
      return topicMap.has(topic);
    }

    return false;
  }

  void _checkInitialized() {
    if (!_initialized) {
      throw Errors.getInternalError(Errors.NOT_INITIALIZED);
    }
  }
}
