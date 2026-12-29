import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:reown_appkit/modal/pages/preview_send/solana_send_builder.dart';
import 'package:reown_appkit/modal/services/blockchain_service/models/token_balance.dart';
import 'package:reown_appkit/reown_appkit.dart' show base58;
import 'package:reown_appkit/solana/solana_web3/programs.dart';
import 'package:reown_appkit/solana/solana_web3/solana_web3.dart'
    hide TokenBalance;

import 'fake_solana_rpc.dart';

Matcher throwsSendError(String text) => throwsA(
  isA<SolanaSendException>().having(
    (e) => e.message,
    'message',
    contains(text),
  ),
);

void main() {
  SolanaSendBuilder builderFor(FakeSolanaRpc rpc) => http.runWithClient(
    () => SolanaSendBuilder(Connection(Cluster.https('rpc.test'))),
    () => rpc.client,
  );

  Future<SolanaPreparedSend> sendToken(
    FakeSolanaRpc rpc, {
    String amount = '5',
    String to = recipient,
    String token = '$solanaChainId:$usdcMint',
    int? decimals = 6,
  }) => builderFor(rpc).prepareToken(
    chainId: solanaChainId,
    sender: sender,
    recipient: to,
    tokenAddress: token,
    amount: amount,
    tokenDecimals: decimals,
  );

  /// Goes through the serialized bytes, which is what the wallet gets.
  List<DecodedInstruction> decode(SolanaPreparedSend send) =>
      decodeInstructions(
        Transaction.deserialize(send.transaction.serialize().asUint8List()),
      );

  group('amounts', () {
    test('are converted to base units exactly', () {
      BigInt units(String amount, int decimals) =>
          SolanaSendBuilder.parseUnits(amount, decimals);

      expect(units('5', 6), BigInt.from(5000000));
      expect(units('0.01', 6), BigInt.from(10000));
      expect(units('0.29', 6), BigInt.from(290000));
      expect(units('1.1', 9), BigInt.from(1100000000));
      expect(units('8.200000000', 6), BigInt.from(8200000));
      expect(units('0', 6), BigInt.zero);
      expect(units('7', 0), BigInt.from(7));
      // More digits than a double can hold
      expect(
        units('18446744073.709551615', 9),
        BigInt.parse('18446744073709551615'),
      );
    });

    test('that are not valid are rejected', () {
      for (final amount in [
        '',
        '.',
        '5.',
        '-1',
        '1e3',
        '0,01',
        '1,000.5',
        '0x10',
        '0.0000001',
      ]) {
        expect(
          () => SolanaSendBuilder.parseUnits(amount, 6),
          throwsSendError('Invalid amount'),
          reason: amount,
        );
      }
    });

    test('are formatted exactly', () {
      expect(SolanaSendBuilder.formatUnits(BigInt.from(10000), 6), '0.01');
      expect(SolanaSendBuilder.formatUnits(BigInt.from(5000000), 6), '5');
      expect(SolanaSendBuilder.formatUnits(BigInt.one, 9), '0.000000001');
      expect(SolanaSendBuilder.formatUnits(BigInt.from(7), 0), '7');
    });

    test('are max only if they are the whole balance', () {
      expect(SolanaSendBuilder.isMaxAmount('1.50', '1.5', 6), isTrue);
      expect(SolanaSendBuilder.isMaxAmount('1.999998', '1.999999', 6), isFalse);
      expect(SolanaSendBuilder.isMaxAmount('1', null, 6), isFalse);
    });
  });

  test('only entries known to be SOL are native', () {
    bool isNative(String? address, String? symbol, String? decimals) =>
        SolanaSendBuilder.isNativeToken(
          TokenBalance(
            chainId: solanaChainId,
            address: address,
            symbol: symbol,
            quantity: Quantity(decimals: decimals),
          ),
        );
    const native = SolanaSendBuilder.nativeTokenAddress;

    expect(isNative(null, 'SOL', '9'), isTrue);
    expect(isNative('', 'SOL', '9'), isTrue);
    expect(isNative(native, 'SOL', '9'), isTrue);
    expect(isNative('$solanaChainId:$native', 'SOL', '9'), isTrue);
    expect(isNative(native, null, null), isTrue);

    // Without an address, the symbol and the decimals are needed
    expect(isNative(null, 'USDC', '6'), isFalse);
    expect(isNative('', 'USDC', '9'), isFalse);
    expect(isNative(null, 'SOL', '6'), isFalse);
    expect(isNative(null, 'SOL', null), isFalse);
    expect(isNative(null, null, '9'), isFalse);

    // Contradictory data
    expect(isNative(native, 'USDC', '6'), isFalse);
    expect(isNative('solana:other:$native', 'SOL', '9'), isFalse);
    expect(isNative('$solanaChainId:$usdcMint', 'SOL', '9'), isFalse);
  });

  group('program helpers', () {
    test('find the associated token address of both token programs', () {
      String address(String wallet, String mint, [Pubkey? program]) =>
          Pubkey.findAssociatedTokenAddress(
            Pubkey.fromBase58(wallet),
            Pubkey.fromBase58(mint),
            tokenProgramId: program,
          ).pubkey.toBase58();

      // Reference value of the SPL token library
      expect(
        address(
          'B8UwBUUnKwCyKuGMbFKWaG7exYdDk2ozZrPg72NyVbfj',
          '7o36UsWR1JQLpZ9PE2gn9L4SQ69CNNiWAXd4Jt7rqz9Z',
        ),
        'DShWnroshVbeUp28oopA3Pu7oFPDBtC1DBmPECXXAQ9n',
      );
      expect(address(recipient, usdcMint), recipientUsdc);
      expect(
        address(recipient, token2022Mint, Pubkey.fromBase58(token2022Program)),
        recipientToken2022,
      );
    });

    test('keep using the original token program by default', () {
      final key = Pubkey.fromBase58(usdcMint);
      final transfer = TokenProgram.transferChecked(
        source: key,
        mint: key,
        destination: key,
        owner: key,
        amount: BigInt.one,
        decimals: 6,
      );
      final create = AssociatedTokenProgram.createIdempotent(
        fundingAccount: key,
        associatedTokenAccount: key,
        associatedTokenAccountOwner: key,
        tokenMint: key,
      );
      expect(transfer.programId.toBase58(), tokenProgram);
      expect(create.keys.last.pubkey.toBase58(), tokenProgram);
    });
  });

  group('token transfer', () {
    const transferAccounts = [
      '$senderUsdc w',
      usdcMint,
      '$recipientUsdc w',
      '$sender ws',
    ];

    test('of 5 USDC', () async {
      final rpc = FakeSolanaRpc.usdc();
      final send = await sendToken(rpc);

      final instruction = decode(send).single;
      expect(instruction.program, tokenProgram);
      expect(instruction.accounts, transferAccounts);
      expect(instruction.data, hasLength(10));
      expect(instruction.data[0], 12); // transferChecked
      expect(readU64(instruction.data, 1), BigInt.from(5000000));
      expect(instruction.data[9], 6);

      final message = send.transaction.message;
      expect(message.accountKeys.first.toBase58(), sender);
      expect(message.header.numRequiredSignatures, 1);
      expect(message.recentBlockhash, rpc.lastBlockhash);
      expect(send.createsTokenAccount, isFalse);
      expect(send.networkCost, BigInt.from(fakeFee));
      // What is simulated is what is sent
      expect(
        rpc.simulated.single.serialize().asUint8List(),
        send.transaction.serialize().asUint8List(),
      );
    });

    test('of 0.01 USDC is exactly 10,000 base units', () async {
      final send = await sendToken(FakeSolanaRpc.usdc(), amount: '0.01');
      expect(readU64(decode(send).single.data, 1), BigInt.from(10000));
      expect(send.formattedAmount, '0.01');
    });

    test('accepts a plain mint address', () async {
      final send = await sendToken(FakeSolanaRpc.usdc(), token: usdcMint);
      expect(decode(send).single.accounts, transferAccounts);
    });

    test('creates the account of the recipient if needed', () async {
      final rpc = FakeSolanaRpc.usdc(recipientHasAccount: false);
      final send = await sendToken(rpc);

      final instructions = decode(send);
      expect(instructions, hasLength(2));
      expect(instructions[0].program, associatedTokenProgram);
      expect(instructions[0].accounts, [
        '$sender ws',
        '$recipientUsdc w',
        recipient,
        usdcMint,
        systemProgram,
        tokenProgram,
      ]);
      expect(instructions[0].data, [1]); // createIdempotent
      expect(instructions[1].accounts, transferAccounts);
      expect(readU64(instructions[1].data, 1), BigInt.from(5000000));

      expect(send.createsTokenAccount, isTrue);
      expect(
        send.networkCost,
        BigInt.from(fakeFee + FakeSolanaRpc.rentFor(165)),
      );
    });

    test('creates the account if its address only holds SOL', () async {
      final rpc = FakeSolanaRpc.usdc(recipientHasAccount: false);
      rpc.accounts[recipientUsdc] = FakeAccount.wallet(lamports: 1000000);
      final send = await sendToken(rpc);
      expect(send.createsTokenAccount, isTrue);
      expect(
        send.networkCost,
        BigInt.from(fakeFee + FakeSolanaRpc.rentFor(165) - 1000000),
      );
    });

    test('of the whole balance does not subtract the fee', () async {
      final send = await sendToken(FakeSolanaRpc.usdc(), amount: '100.000000');
      expect(readU64(decode(send).single.data, 1), BigInt.from(100000000));
    });

    test('keeps everything but the blockhash when refreshed', () async {
      final rpc = FakeSolanaRpc.usdc(recipientHasAccount: false);
      final send = await sendToken(rpc);
      final refreshed = await builderFor(rpc).refresh(send);

      expect(refreshed.transaction.blockhash, rpc.lastBlockhash);
      expect(
        refreshed.transaction.blockhash,
        isNot(send.transaction.blockhash),
      );
      expect(
        refreshed
            .withBlockhash(send.transaction.blockhash)
            .transaction
            .serialize()
            .asUint8List(),
        send.transaction.serialize().asUint8List(),
      );
    });
  });

  group('token transfer is blocked', () {
    test('without a token address', () async {
      final rpc = FakeSolanaRpc.usdc();
      await expectLater(
        sendToken(rpc, token: ''),
        throwsSendError('its address is missing'),
      );
      expect(rpc.requests, isEmpty);
    });

    test('if there is not enough SOL for the fee', () async {
      final rpc = FakeSolanaRpc.usdc();
      rpc.accounts[sender] = FakeAccount.wallet(lamports: fakeFee - 1);
      await expectLater(
        sendToken(rpc),
        throwsSendError('Not enough SOL: 0.000005 SOL needed'),
      );
    });

    test('if there is not enough SOL to create the account', () async {
      final rpc = FakeSolanaRpc.usdc(recipientHasAccount: false);
      rpc.accounts[sender] = FakeAccount.wallet(lamports: 100000);
      await expectLater(
        sendToken(rpc),
        throwsSendError('to create the recipient\'s token account'),
      );
    });

    test('if there is not enough balance', () async {
      await expectLater(
        sendToken(FakeSolanaRpc.usdc(), amount: '100.000001'),
        throwsSendError('Insufficient funds'),
      );
      final rpc = FakeSolanaRpc.usdc()..accounts.remove(senderUsdc);
      await expectLater(sendToken(rpc), throwsSendError('Insufficient funds'));
    });

    test('if the decimals do not match the mint', () async {
      await expectLater(
        sendToken(FakeSolanaRpc.usdc(), decimals: 9),
        throwsSendError('doesn\'t match the network'),
      );
    });

    test('if the mint is missing or is not a mint', () async {
      final rpc = FakeSolanaRpc.usdc()..accounts.remove(usdcMint);
      await expectLater(sendToken(rpc), throwsSendError('supported'));
      rpc.accounts[usdcMint] = FakeAccount.wallet();
      await expectLater(sendToken(rpc), throwsSendError('supported'));
      rpc.accounts[usdcMint] = rpc.accounts[senderUsdc]!;
      await expectLater(sendToken(rpc), throwsSendError('supported'));
    });

    test('if the token address is not valid', () async {
      for (final token in [
        'eip155:1:0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48',
        'solana:other:$usdcMint',
        '$solanaChainId:abc',
        SolanaSendBuilder.nativeTokenAddress,
      ]) {
        await expectLater(
          sendToken(FakeSolanaRpc.usdc(), token: token),
          throwsSendError('Invalid token address'),
          reason: token,
        );
      }
    });

    test('if the recipient can not receive it', () async {
      final rpc = FakeSolanaRpc.usdc();
      final short = base58.encode(Uint8List(31)..fillRange(0, 31, 7));
      for (final (to, error) in [
        (short, 'Invalid recipient address'),
        ('not an address', 'Invalid recipient address'),
        (sender, 'your own address'),
        (recipientUsdc, 'token account'),
        (usdcMint, 'token account'),
        (offCurveRecipient, 'not a wallet address'),
      ]) {
        await expectLater(
          sendToken(rpc, to: to),
          throwsSendError(error),
          reason: to,
        );
      }
    });

    test('unless a program address already has an account', () async {
      final rpc = FakeSolanaRpc.usdc();
      rpc.accounts[offCurveRecipientUsdc] = fakeTokenAccount(
        mint: usdcMint,
        owner: offCurveRecipient,
      );
      final send = await sendToken(rpc, to: offCurveRecipient);
      expect(decode(send).single.accounts[2], '$offCurveRecipientUsdc w');
    });

    test('if the account of the recipient is not usable', () async {
      final rpc = FakeSolanaRpc.usdc();
      rpc.accounts[recipientUsdc] = fakeTokenAccount(
        mint: usdcMint,
        owner: offCurveRecipient,
      );
      await expectLater(sendToken(rpc), throwsSendError('Unexpected'));
      rpc.accounts[recipientUsdc] = fakeTokenAccount(
        mint: usdcMint,
        owner: recipient,
        state: 2,
      );
      await expectLater(sendToken(rpc), throwsSendError('frozen'));
    });

    test('if the network can not be read', () async {
      for (final method in [
        'getMultipleAccounts',
        'getLatestBlockhash',
        'getFeeForMessage',
        'getMinimumBalanceForRentExemption',
        'simulateTransaction',
      ]) {
        final rpc = FakeSolanaRpc.usdc(recipientHasAccount: false);
        rpc.failingMethods.add(method);
        await expectLater(
          sendToken(rpc),
          throwsSendError('Couldn\'t read'),
          reason: method,
        );
      }
    });

    test('if the simulation fails', () async {
      final rpc = FakeSolanaRpc.usdc();
      rpc.simulationError = {
        'InstructionError': [
          0,
          {'Custom': 1},
        ],
      };
      await expectLater(sendToken(rpc), throwsSendError('Nothing was sent'));
      rpc.simulationError = {
        'InsufficientFundsForRent': {'account_index': 0},
      };
      await expectLater(sendToken(rpc), throwsSendError('Not enough SOL'));
    });
  });

  group('Token-2022', () {
    FakeSolanaRpc rpcWith(
      Map<int, List<int>> mintExtensions, {
      bool recipientHasAccount = false,
      Map<int, List<int>> recipientExtensions = const {},
    }) => FakeSolanaRpc({
      sender: FakeAccount.wallet(),
      token2022Mint: fakeMint(
        program: token2022Program,
        extensions: mintExtensions,
      ),
      senderToken2022: fakeTokenAccount(
        mint: token2022Mint,
        owner: sender,
        amount: 100000000,
        program: token2022Program,
        extensions: {7: []},
      ),
      if (recipientHasAccount)
        recipientToken2022: fakeTokenAccount(
          mint: token2022Mint,
          owner: recipient,
          program: token2022Program,
          extensions: {7: [], ...recipientExtensions},
        ),
    });

    Future<SolanaPreparedSend> send(FakeSolanaRpc rpc) =>
        sendToken(rpc, token: '$solanaChainId:$token2022Mint');

    List<int> feeConfig({int current = 0, int next = 0}) {
      final bytes = Uint8List(108);
      bytes.buffer.asByteData()
        ..setUint16(88, current, Endian.little)
        ..setUint16(106, next, Endian.little);
      return bytes;
    }

    test('uses its program for the transfer and the accounts', () async {
      final instructions = decode(await send(rpcWith({})));
      expect(instructions[0].program, associatedTokenProgram);
      expect(instructions[0].accounts, [
        '$sender ws',
        '$recipientToken2022 w',
        recipient,
        token2022Mint,
        systemProgram,
        token2022Program,
      ]);
      expect(instructions[1].program, token2022Program);
      expect(instructions[1].accounts, [
        '$senderToken2022 w',
        token2022Mint,
        '$recipientToken2022 w',
        '$sender ws',
      ]);
      expect(instructions[1].data[0], 12);
      expect(readU64(instructions[1].data, 1), BigInt.from(5000000));
      expect(instructions[1].data[9], 6);
    });

    test('allows inactive extensions and sizes the account', () async {
      // Same extensions as a widely used stablecoin
      final prepared = await send(
        rpcWith({
          3: Uint8List(32),
          12: Uint8List(32),
          1: feeConfig(),
          4: Uint8List(65),
          16: Uint8List(129),
          14: Uint8List(64),
          18: Uint8List(64),
          19: Uint8List(90),
        }),
      );
      expect(
        prepared.networkCost,
        BigInt.from(fakeFee + FakeSolanaRpc.rentFor(187)),
      );
    });

    test('blocks mints that can not be sent safely', () async {
      final cases = <String, Map<int, List<int>>>{
        'charges a transfer fee': {1: feeConfig(current: 50, next: 50)},
        'transfer fee, so': {1: feeConfig(next: 50)},
        'custom program': {14: Uint8List(64)..[63] = 1},
        'not transferable': {9: []},
        'paused': {26: Uint8List(33)..[32] = 1},
        'approved account': {
          6: [2],
        },
        // Interest bearing, scaled amount, confidential burn and unknown
        'a feature': {10: Uint8List(52)},
        'feature that': {25: Uint8List(56)},
        'uses a feature': {24: Uint8List(196)},
        'isn\'t supported': {999: []},
      };
      for (final MapEntry(key: error, value: extensions) in cases.entries) {
        await expectLater(
          send(rpcWith(extensions)),
          throwsSendError(error),
          reason: '$extensions',
        );
      }
    });

    test('blocks malformed extensions', () async {
      final rpc = rpcWith({3: Uint8List(32)});
      final data = rpc.accounts[token2022Mint]!.data;
      data[168] = 0xff; // length beyond the end of the data
      await expectLater(send(rpc), throwsSendError('unknown token format'));
    });

    test('handles the settings of the account of the recipient', () async {
      // Accounts that need approval are fine once they have it
      await send(
        rpcWith({
          6: [2],
        }, recipientHasAccount: true),
      );
      await send(
        rpcWith(
          {},
          recipientHasAccount: true,
          recipientExtensions: {
            8: [0],
          },
        ),
      );
      await expectLater(
        send(
          rpcWith(
            {},
            recipientHasAccount: true,
            recipientExtensions: {
              8: [1],
            },
          ),
        ),
        throwsSendError('memo'),
      );
    });
  });

  group('SOL transfer', () {
    FakeSolanaRpc solRpc() => FakeSolanaRpc({});

    Future<SolanaPreparedSend> send(
      FakeSolanaRpc rpc,
      String amount, {
      bool isMaxSend = false,
      String to = recipient,
    }) => builderFor(rpc).prepareNative(
      sender: sender,
      recipient: to,
      amount: amount,
      isMaxSend: isMaxSend,
    );

    test('is a system transfer', () async {
      final prepared = await send(solRpc(), '0.01');
      final instruction = decode(prepared).single;
      expect(instruction.program, systemProgram);
      expect(instruction.accounts, ['$sender ws', '$recipient w']);
      expect(instruction.data, hasLength(12));
      expect(instruction.data.sublist(0, 4), [2, 0, 0, 0]);
      expect(readU64(instruction.data, 4), BigInt.from(10000000));
      expect(prepared.networkCost, BigInt.from(5000 + 150 * 100));
    });

    FakeSolanaRpc balancesRpc({int? recipientLamports}) => FakeSolanaRpc({
      sender: FakeAccount.wallet(lamports: 1500000000),
      if (recipientLamports != null)
        recipient: FakeAccount.wallet(lamports: recipientLamports),
    })..checksBalances = true;

    test('of the whole balance keeps the network cost and the minimum balance '
        'of the account', () async {
      final prepared = await send(balancesRpc(), '1.5', isMaxSend: true);
      expect(
        readU64(decode(prepared).single.data, 4),
        BigInt.from(1500000000 - 20000 - FakeSolanaRpc.rentFor(0)),
      );
      expect(prepared.networkCost, BigInt.from(20000));
      await expectLater(
        send(balancesRpc(), '0.00001', isMaxSend: true),
        throwsSendError('Insufficient funds'),
      );
    });

    test('is blocked if the network would reject it', () async {
      // More than the balance
      await expectLater(
        send(balancesRpc(), '3'),
        throwsSendError('Insufficient funds'),
      );
      // Leaves less than the minimum in the sender
      await expectLater(
        send(balancesRpc(), '1.4999'),
        throwsSendError('Your account must keep at least 0.00089088 SOL'),
      );
      // Not enough to open the account of the recipient
      await expectLater(
        send(balancesRpc(), '0.000001'),
        throwsSendError('The recipient must have at least 0.00089088 SOL'),
      );
      expect(
        (await send(
          balancesRpc(recipientLamports: 1000000),
          '0.000001',
        )).amount,
        BigInt.from(1000),
      );
      await expectLater(
        send(solRpc()..simulationError = 'AccountNotFound', '1'),
        throwsSendError('The network rejected a test of this transfer'),
      );
    });

    test('is blocked if the recipient is not a wallet', () async {
      final rpc = FakeSolanaRpc({
        usdcMint: fakeMint(),
        recipientUsdc: fakeTokenAccount(mint: usdcMint, owner: recipient),
        tokenProgram: FakeAccount(
          owner: 'BPFLoader2111111111111111111111111111111111',
          data: Uint8List(0),
          executable: true,
        ),
      });
      for (final to in [usdcMint, recipientUsdc]) {
        await expectLater(
          send(rpc, '0.01', to: to),
          throwsSendError('The recipient is a token'),
        );
      }
      await expectLater(
        send(rpc, '0.01', to: tokenProgram),
        throwsSendError('not a wallet address'),
      );
      // Programs like multisig vaults can receive SOL
      await send(rpc, '0.01', to: offCurveRecipient);
    });

    test('is blocked for an incomplete address', () async {
      final short = base58.encode(Uint8List(31)..fillRange(0, 31, 7));
      await expectLater(
        send(solRpc(), '1', to: short),
        throwsSendError('Invalid recipient address'),
      );
    });
  });
}
