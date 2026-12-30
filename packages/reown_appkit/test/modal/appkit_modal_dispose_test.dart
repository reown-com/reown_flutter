import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:logger/logger.dart';
import 'package:reown_appkit/modal/services/analytics_service/i_analytics_service.dart';
import 'package:reown_appkit/modal/services/blockchain_service/i_blockchain_service.dart';
import 'package:reown_appkit/modal/services/blockchain_service/models/token_balance.dart';
import 'package:reown_appkit/modal/services/coinbase_service/i_coinbase_service.dart';
import 'package:reown_appkit/modal/services/coinbase_service/models/coinbase_events.dart';
import 'package:reown_appkit/modal/services/explorer_service/i_explorer_service.dart';
import 'package:reown_appkit/modal/services/magic_service/i_magic_service.dart';
import 'package:reown_appkit/modal/services/magic_service/models/magic_events.dart';
import 'package:reown_appkit/modal/services/network_service/i_network_service.dart';
import 'package:reown_appkit/modal/services/phantom_service/i_phantom_service.dart';
import 'package:reown_appkit/modal/services/phantom_service/models/phantom_events.dart';
import 'package:reown_appkit/modal/services/solflare_service/i_solflare_service.dart';
import 'package:reown_appkit/modal/services/solflare_service/models/solflare_events.dart';
import 'package:reown_appkit/reown_appkit.dart';
import 'package:reown_core/connectivity/i_connectivity.dart';
import 'package:reown_core/events/models/basic_event.dart';
import 'package:reown_core/relay_client/i_relay_client.dart';
import 'package:reown_core/store/i_store.dart';

class _Relay extends Fake implements IRelayClient {
  @override
  final Event onRelayClientConnect = Event();
  @override
  final Event onRelayClientDisconnect = Event();
  @override
  final Event<ErrorEvent> onRelayClientError = Event();
  @override
  bool get isConnected => false;
}

class _Offline extends Fake implements IConnectivity {
  @override
  final ValueNotifier<bool> isOnline = ValueNotifier(false);
}

class _EmptyStore extends Fake implements IStore<Map<String, dynamic>> {
  @override
  bool has(String key) => false;
}

class _Core extends Fake implements IReownCore {
  @override
  String get projectId => '00000000000000000000000000000000';
  @override
  final Logger logger = Logger(level: Level.off);
  @override
  final IRelayClient relayClient = _Relay();
  @override
  final IConnectivity connectivity = _Offline();
  @override
  final IStore<Map<String, dynamic>> storage = _EmptyStore();
}

class _NoPairings extends Fake implements IPairingStore {
  @override
  List<PairingInfo> getAll() => [];
}

class _NoSessions extends Fake implements ISessions {
  @override
  List<SessionData> getAll() => [];
}

class _AppKit extends Fake implements IReownAppKit {
  @override
  final IReownCore core = _Core();
  @override
  final PairingMetadata metadata = const PairingMetadata(
    name: '',
    description: '',
    url: '',
    icons: [],
  );
  @override
  final IPairingStore pairings = _NoPairings();
  @override
  final ISessions sessions = _NoSessions();
  @override
  final Event<SessionConnect> onSessionConnect = Event();
  @override
  final Event<SessionDelete> onSessionDelete = Event();
  @override
  final Event<SessionExpire> onSessionExpire = Event();
  @override
  final Event<SessionUpdate> onSessionUpdate = Event();
  @override
  final Event<SessionEvent> onSessionEvent = Event();
  @override
  final Event<SessionAuthResponse> onSessionAuthResponse = Event();

  @override
  Future<void> init() async {}

  @override
  void registerEventHandler({
    required String chainId,
    required String event,
    dynamic Function(String, dynamic)? handler,
  }) {}
}

class _Networks extends Fake implements INetworkService {
  @override
  Future<void> init() async {}
}

class _Explorer extends Fake implements IExplorerService {
  @override
  Set<String>? get includedWalletIds => null;
  @override
  Set<String>? get excludedWalletIds => null;
  @override
  Future<void> init() async {}
}

class _Analytics extends Fake implements IAnalyticsService {
  @override
  Future<void> init({String? eventsUrl}) async {}
  @override
  Future<void> sendEvent(BasicCoreEvent event) async {}
}

class _Blockchain extends Fake implements IBlockChainService {
  @override
  TokenBalance? selectedSendToken;
  @override
  Future<void> init() async {}
}

class _Magic extends Fake implements IMagicService {
  @override
  final Event<MagicSessionEvent> onMagicLoginRequest = Event();
  @override
  final Event<MagicLoginEvent> onMagicLoginSuccess = Event();
  @override
  final Event<MagicConnectEvent> onMagicConnect = Event();
  @override
  final Event<MagicSessionEvent> onMagicUpdate = Event();
  @override
  final Event<MagicErrorEvent> onMagicError = Event();
  @override
  final Event<MagicRequestEvent> onMagicRpcRequest = Event();
  @override
  Future<void> init({String? chainId}) async {}
}

class _Coinbase extends Fake implements ICoinbaseService {
  @override
  final Event<CoinbaseConnectEvent> onCoinbaseConnect = Event();
  @override
  final Event<CoinbaseErrorEvent> onCoinbaseError = Event();
  @override
  final Event<CoinbaseSessionEvent> onCoinbaseSessionUpdate = Event();
  @override
  Future<void> init() async {}
}

class _Phantom extends Fake implements IPhantomService {
  @override
  final Event<PhantomConnectEvent> onPhantomConnect = Event();
  @override
  final Event<PhantomErrorEvent> onPhantomError = Event();
  @override
  Future<void> init() async {}
}

class _Solflare extends Fake implements ISolflareService {
  @override
  final Event<SolflareConnectEvent> onSolflareConnect = Event();
  @override
  final Event<SolflareErrorEvent> onSolflareError = Event();
  @override
  Future<void> init() async {}
}

void main() {
  tearDown(() => GetIt.I.reset());

  testWidgets('an initialized modal can be disposed', (tester) async {
    GetIt.I
      ..registerSingleton<INetworkService>(_Networks())
      ..registerSingleton<IExplorerService>(_Explorer())
      ..registerSingleton<IAnalyticsService>(_Analytics())
      ..registerSingleton<IBlockChainService>(_Blockchain())
      ..registerSingleton<IMagicService>(_Magic())
      ..registerSingleton<ICoinbaseService>(_Coinbase())
      ..registerSingleton<IPhantomService>(_Phantom())
      ..registerSingleton<ISolflareService>(_Solflare());
    await tester.pumpWidget(const SizedBox());
    final modal = ReownAppKitModal(
      context: tester.element(find.byType(SizedBox)),
      appKit: _AppKit(),
      disconnectOnDispose: false,
    );
    // Only the modal keeps it registered from here, as in an app
    GetIt.I.releaseInstance(GetIt.I<IBlockChainService>());
    await modal.init();
    expect(modal.status, ReownAppKitModalStatus.initialized);
    var notified = 0;
    modal.addListener(() => notified++);

    var disposed = false;
    final done = modal.dispose().then((_) => disposed = true);
    await tester.pump(const Duration(seconds: 1));
    await done;

    expect(disposed, isTrue);
    expect(notified, 1);
    expect(GetIt.I.isRegistered<IBlockChainService>(), isFalse);
  });
}
