import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reown_appkit/modal/services/explorer_service/explorer_service.dart';
import 'package:reown_appkit/reown_appkit.dart';

const _coinbaseId =
    'fd20dc426fb37566d803205b19bbc1d4096b248ac04548e3cfb6b3a38bd033aa';
const _metamaskId =
    'c57ca95b47569778a828d19178114f4db188b89b763c899ba0be274e97267d96';

Map<String, dynamic> _listingJson(String id, String name) => {
  'id': id,
  'name': name,
  'homepage': 'https://example.com',
  'image_id': 'image',
  'order': 1,
  'mobile_link': '${name.toLowerCase()}://',
};

ReownAppKitModalWalletInfo _walletInfo(String id, String name) =>
    ReownAppKitModalWalletInfo(
      listing: AppKitModalWalletListing.fromJson(_listingJson(id, name)),
      installed: true,
    );

Future<IReownCore> _core() async {
  final core = ReownCore(projectId: '', memoryStore: true);
  await core.storage.init();
  return core;
}

Future<void> _storeRecentWallet(
  IReownCore core,
  ReownAppKitModalWalletInfo wallet,
) async {
  // Same format as ExplorerStorage.storeData (keyed by reown_core's version)
  final timestamp = DateTime.now().millisecondsSinceEpoch;
  await core.storage.set('$packageVersion//connectedWallet', {
    '$timestamp': jsonEncode(wallet.copyWith(recent: true).toJson()),
  });
}

Future<void> _storeCachedList(
  IReownCore core,
  String key,
  List<ReownAppKitModalWalletInfo> wallets,
) async {
  // Same format as ExplorerStorage.storeData (keyed by reown_core's version)
  final timestamp = DateTime.now().millisecondsSinceEpoch;
  await core.storage.set('$packageVersion//$key', {
    '$timestamp': jsonEncode(wallets.map((e) => e.toJson()).toList()),
  });
}

http.Client _emptyListingsClient() => MockClient(
  (_) async => http.Response(
    jsonEncode({
      'count': 0,
      'nextPage': null,
      'previousPage': null,
      'data': [],
    }),
    200,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Coinbase Wallet is in unsupportedWalletIds', () {
    expect(ExplorerService.unsupportedWalletIds, contains(_coinbaseId));
  });

  group('search', () {
    test(
      'excludes unsupported wallets in the request and in the results',
      () async {
        Uri? requestedUri;
        final client = MockClient((request) async {
          requestedUri = request.url;
          return http.Response(
            jsonEncode({
              'count': 2,
              'nextPage': null,
              'previousPage': null,
              'data': [
                // The API might still return it (e.g. with a mobile_link)
                _listingJson(_coinbaseId, 'Coinbase'),
                _listingJson(_metamaskId, 'MetaMask'),
              ],
            }),
            200,
          );
        });
        final explorer = ExplorerService(
          core: await _core(),
          referer: 'test',
          httpClient: client,
        );

        explorer.search(query: 'co');
        await Future.doWhile(() async {
          await Future.delayed(const Duration(milliseconds: 10));
          return explorer.listings.value.isEmpty;
        }).timeout(const Duration(seconds: 2));

        final ids = explorer.listings.value.map((e) => e.listing.id);
        expect(ids, [_metamaskId]);
        expect(requestedUri!.queryParameters['exclude'], contains(_coinbaseId));
      },
    );
  });

  group('cached lists', () {
    test('cached installed and featured lists drop Coinbase', () async {
      final core = await _core();
      for (final key in ['installedWallets', 'featuredWallets']) {
        await _storeCachedList(core, key, [
          _walletInfo(_coinbaseId, 'Coinbase'),
          _walletInfo(_metamaskId, 'MetaMask'),
        ]);
      }
      final explorer = ExplorerService(
        core: core,
        referer: 'test',
        httpClient: _emptyListingsClient(),
      );

      await explorer.loadInitialWallets();

      final ids = explorer.listings.value.map((e) => e.listing.id);
      expect(ids, isNot(contains(_coinbaseId)));
      expect(ids, contains(_metamaskId));
    });
  });

  group('recent wallet', () {
    test('a stored Coinbase recent wallet is dropped and deleted', () async {
      final core = await _core();
      await _storeRecentWallet(core, _walletInfo(_coinbaseId, 'Coinbase'));
      final explorer = ExplorerService(core: core, referer: 'test');

      await explorer.loadRecentWallet();

      expect(explorer.listings.value, isEmpty);
      expect(explorer.getConnectedWallet(), isNull);
      expect(core.storage.has('$packageVersion//connectedWallet'), isFalse);
    });

    test('a stored supported recent wallet is still shown', () async {
      final core = await _core();
      await _storeRecentWallet(core, _walletInfo(_metamaskId, 'MetaMask'));
      final explorer = ExplorerService(core: core, referer: 'test');

      await explorer.loadRecentWallet();

      expect(explorer.listings.value.single.listing.id, _metamaskId);
      expect(explorer.listings.value.single.recent, isTrue);
      expect(explorer.getConnectedWallet()?.listing.id, _metamaskId);
    });

    test('getConnectedWallet ignores a stored Coinbase wallet', () async {
      final core = await _core();
      await _storeRecentWallet(core, _walletInfo(_coinbaseId, 'Coinbase'));
      final explorer = ExplorerService(core: core, referer: 'test');

      expect(explorer.getConnectedWallet(), isNull);
    });

    test('storeConnectedWallet does not store Coinbase', () async {
      final core = await _core();
      final explorer = ExplorerService(core: core, referer: 'test');

      await explorer.storeConnectedWallet(_walletInfo(_coinbaseId, 'Coinbase'));

      expect(core.storage.has('$packageVersion//connectedWallet'), isFalse);
      expect(explorer.listings.value, isEmpty);
    });
  });
}
