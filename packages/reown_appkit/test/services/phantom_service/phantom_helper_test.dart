import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pinenacl/x25519.dart' as pncl;
import 'package:reown_appkit/modal/services/phantom_service/phantom_helper.dart';
import 'package:reown_appkit/modal/services/phantom_service/utils/phantom_utils.dart';
import 'package:reown_core/reown_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const projectId = 'abcdef01234567890abcdef012345678';
  const appUrl = 'https://appkit-lab.reown.com';
  const redirectLink = 'https://appkit-lab.reown.com/flutter_appkit';

  PhantomHelper buildHelper() {
    final linkModeUrl = PhantomUtils.defaultListingData.linkMode;
    return PhantomHelper(
      redirect: Redirect(
        native: 'phantom://',
        universal: linkModeUrl,
        linkMode: true,
      ),
      appUrl: appUrl,
      redirectLink: redirectLink,
      core: ReownCore(projectId: projectId, memoryStore: true),
    );
  }

  test('default Phantom listing uses phantom.com link mode', () {
    expect(PhantomUtils.defaultListingData.linkMode, 'https://phantom.com');
  });

  group('PhantomHelper with link mode', () {
    test('buildConnectionUri targets phantom.com/ul/v1/connect', () {
      final uri = buildHelper().buildConnectionUri();

      expect(uri.scheme, 'https');
      expect(uri.host, 'phantom.com');
      expect(uri.path, '/ul/v1/connect');
      expect(uri.toString(), startsWith('https://phantom.com/ul/v1/connect?'));
      expect(uri.queryParameters['app_url'], appUrl);
      expect(
        uri.queryParameters['redirect_link'],
        '$redirectLink?phantomRequest=connect',
      );
    });

    test('buildSignMessageUri targets phantom.com/ul/v1/signMessage', () async {
      final helper = buildHelper();

      // Simulate Phantom's /connect callback so a shared secret exists.
      final phantomKey = pncl.PrivateKey.generate().publicKey;
      await helper.decryptPayload({
        'phantomRequest': 'connect',
        'phantom_encryption_public_key': base58.encode(
          Uint8List.fromList(phantomKey.asTypedList),
        ),
      });

      final uri = helper.buildSignMessageUri(message: 'hello');

      expect(uri.scheme, 'https');
      expect(uri.host, 'phantom.com');
      expect(
        uri.toString(),
        startsWith('https://phantom.com/ul/v1/signMessage?'),
      );
      expect(uri.queryParameters['payload'], isNotEmpty);
    });
  });
}
