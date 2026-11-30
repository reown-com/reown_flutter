import 'package:flutter_test/flutter_test.dart';
import 'package:reown_appkit/reown_appkit.dart';

// Shape of a Coinbase Wallet session stored by reown_appkit < 2.0.0
// (ReownAppKitModalSession.toMap() with CoinbaseData).
final _legacyCoinbaseSession = <String, dynamic>{
  'coinbaseData': {
    'address': '0x1234567890abcdef1234567890abcdef12345678',
    'chainName': 'Ethereum',
    'chainId': 'eip155:1',
    'self': {
      'publicKey': 'abc',
      'metadata': {
        'name': 'dApp',
        'description': '',
        'url': 'https://example.com',
        'icons': <String>[],
      },
    },
    'peer': {
      'publicKey': '',
      'metadata': {
        'name': 'Coinbase Wallet',
        'description': '',
        'url': 'https://www.coinbase.com/wallet/',
        'icons': <String>[],
      },
    },
  },
  'isSmartAccount': false,
};

void main() {
  test('a stored Coinbase session reads as no session', () {
    final session = ReownAppKitModalSession.fromMap(_legacyCoinbaseSession);

    expect(session.sessionService, ReownAppKitModalConnector.none);
    expect(session.sessionService.noSession, isTrue);
    expect(session.getApprovedChains(), isNull);
    expect(session.getAddress('eip155'), isNull);
    expect(session.toMap().containsKey('coinbaseData'), isFalse);
  });

  test('deprecated Coinbase getters are always false', () {
    for (final connector in ReownAppKitModalConnector.values) {
      // ignore: deprecated_member_use_from_same_package
      expect(connector.isCoinbase, isFalse);
    }
  });
}
