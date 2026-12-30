import 'dart:async';
import 'dart:convert';

import 'package:get_it/get_it.dart';
import 'package:reown_appkit/modal/constants/string_constants.dart';

import 'package:reown_appkit/modal/services/explorer_service/i_explorer_service.dart';
import 'package:reown_appkit/modal/services/phantom_service/i_phantom_service.dart';
import 'package:reown_appkit/modal/services/phantom_service/models/phantom_data.dart';
import 'package:reown_appkit/modal/services/phantom_service/models/phantom_events.dart';
import 'package:reown_appkit/modal/services/phantom_service/phantom_helper.dart';
import 'package:reown_appkit/modal/services/phantom_service/phantom_transaction_sender.dart';
import 'package:reown_appkit/modal/services/phantom_service/utils/phantom_utils.dart';
import 'package:reown_appkit/modal/services/third_party_wallet_service.dart';
import 'package:reown_appkit/reown_appkit.dart';
import 'package:reown_appkit/solana/solana_web3/solana_web3.dart' as solana;

class PhantomService implements IPhantomService {
  String _iconImage = '';
  ReownAppKitModalWalletInfo? _phantomWalletData;
  PhantomHelper? _phantomHelper;

  late final PairingMetadata _metadata;
  late final IReownCore _core;

  String? _selectedChainId;

  IExplorerService get _explorerService => GetIt.I<IExplorerService>();

  @override
  ConnectionMetadata get walletMetadata => ConnectionMetadata(
    metadata: PairingMetadata(
      name: _phantomWalletData?.listing.name ?? 'Phantom Wallet',
      description: _phantomWalletData?.listing.description ?? '',
      url: _phantomWalletData?.listing.homepage ?? '',
      icons: [_iconImage],
      redirect: Redirect(
        native: _phantomWalletData?.listing.mobileLink,
        universal: _phantomWalletData?.listing.linkMode,
        linkMode: _phantomWalletData?.listing.linkMode != null,
      ),
    ),
    publicKey: '',
  );

  @override
  List<String> get walletSupportedMethods =>
      NetworkUtils.defaultNetworkMethods[NetworkUtils.solana]!
        ..remove('solana_getAccounts');

  @override
  Event<PhantomConnectEvent> onPhantomConnect = Event<PhantomConnectEvent>();

  @override
  Event<PhantomErrorEvent> onPhantomError = Event<PhantomErrorEvent>();

  @override
  Event<PhantomResponseEvent> get onPhantomResponse =>
      Event<PhantomResponseEvent>();

  PhantomService({required PairingMetadata metadata, required IReownCore core})
    : _metadata = metadata,
      _core = core;

  @override
  Future<void> init() async {
    _phantomWalletData =
        (await _explorerService.getPhantomWalletObject()) ??
        ReownAppKitModalWalletInfo(
          listing: PhantomUtils.defaultListingData,
          installed: false,
          recent: false,
        );

    _iconImage = _explorerService.getWalletIcon(_phantomWalletData);

    final dappRedirect = (_metadata.redirect?.linkMode == true)
        ? _metadata.redirect?.universal
        : _metadata.redirect?.native;

    _phantomHelper = PhantomHelper(
      universalLink:
          _phantomWalletData!.listing.linkMode ??
          PhantomUtils.defaultListingData.linkMode!,
      appUrl: _metadata.url,
      redirectLink: dappRedirect ?? '',
      core: _core,
    );
  }

  @override
  Future<String> get dappPublicKey async => _phantomHelper?.dappPublicKey ?? '';

  @override
  Future<String> get walletPublicKey async =>
      _phantomHelper?.walletPublicKey ?? '';

  @override
  Future<bool> isConnected() async {
    try {
      return _phantomHelper!.restoreSession();
    } catch (e, s) {
      _core.logger.e('[$runtimeType] isConnected $e', stackTrace: s);
    }

    return false;
  }

  @override
  Future<void> connect({String? chainId}) async {
    // await _checkInstalled();
    try {
      final solanaNets = ReownAppKitModalNetworks.getAllSupportedNetworks(
        namespace: NetworkUtils.solana,
      ).where((c) => !c.isTestNetwork);
      if (solanaNets.isEmpty) {
        throw ThirdPartyWalletUnsupportedChains(
          walletName: walletMetadata.metadata.name,
          message:
              '${walletMetadata.metadata.name} requires Solana network to connect',
        );
      }

      _selectedChainId = chainId ?? solanaNets.first.chainId;

      final namespace = NamespaceUtils.getNamespaceFromChain(_selectedChainId!);
      if (namespace != NetworkUtils.solana) {
        _selectedChainId = solanaNets.first.chainId;
      }

      final selectedCluster = PhantomUtils.walletClusters[_selectedChainId];
      final phantomUri = _phantomHelper?.buildConnectionUri(
        cluster: selectedCluster,
      );
      _core.logger.d('[$runtimeType] connect $phantomUri');
      await ReownCoreUtils.openURL(phantomUri.toString());
    } catch (e, s) {
      if (e is ThirdPartyWalletException) {
        _core.logger.e('[$runtimeType] ${e.message}', stackTrace: s);
        rethrow;
      }

      final errorMessage = '${walletMetadata.metadata.name} connect error';
      _core.logger.e('[$runtimeType] $errorMessage', error: e, stackTrace: s);
      onPhantomError.broadcast(PhantomErrorEvent(-1, errorMessage));
      throw ThirdPartyWalletException(errorMessage, e, s);
    }
  }

  Completer<dynamic> _requestCompleter = Completer<dynamic>();
  @override
  Future<dynamic> request({
    required String chainId,
    required SessionRequestParams request,
  }) async {
    if (request.method == 'solana_signAndSendTransaction') {
      return _signAndSendTransaction(chainId: chainId, request: request);
    }
    // await _checkInstalled();
    _core.logger.d(
      '[$runtimeType] ${request.method} ${jsonEncode(request.params)}',
    );
    _requestCompleter = Completer<dynamic>();

    try {
      late final Uri requestUri;
      switch (request.method) {
        case 'solana_signMessage':
          requestUri = _phantomHelper!.buildSignMessageUri(
            message: request.params['message'],
          );
        case 'solana_signTransaction':
          requestUri = _phantomHelper!.buildSignTransactionUri(
            transaction: request.params['transaction'],
          );
        case 'solana_signAllTransactions':
          requestUri = _phantomHelper!.buildUriSignAllTransactions(
            transactions: request.params['transactions'],
          );
        default:
          throw ThirdPartyWalletException('${request.method} unimplemented');
      }

      _core.logger.d('[$runtimeType] request  $requestUri');
      await ReownCoreUtils.openURL(requestUri.toString());
    } catch (e, s) {
      final errorMessage = '${walletMetadata.metadata.name} request error';
      _core.logger.e('[$runtimeType] $errorMessage', error: e, stackTrace: s);
      onPhantomError.broadcast(PhantomErrorEvent(-1, errorMessage));
      throw ThirdPartyWalletException(errorMessage, e, s);
    }

    return _requestCompleter.future;
  }

  /// Phantom removed its `signAndSendTransaction` deeplink, so it signs the
  /// transaction and this sends it.
  Future<dynamic> _signAndSendTransaction({
    required String chainId,
    required SessionRequestParams request,
  }) async {
    final network = ReownAppKitModalNetworks.getNetworkInfo(
      NetworkUtils.solana,
      chainId,
    );
    if (network == null) {
      throw ThirdPartyWalletException('$chainId is not a supported network');
    }

    // Before opening the wallet, for the user not to sign it in vain
    final requested = PhantomTransactionSender.parse(
      request.params['transaction'],
    );
    final response = await this.request(
      chainId: chainId,
      request: SessionRequestParams(
        method: 'solana_signTransaction',
        params: request.params,
      ),
    );
    if (response is Map && response.containsKey('errorCode')) return response;

    final signed = response is Map ? response['transaction'] : null;
    if (signed is! String) {
      throw ThirdPartyWalletException(
        '${walletMetadata.metadata.name} didn\'t return the transaction',
      );
    }

    final rpcUrl = network.extraRpcUrls.firstOrNull ?? network.rpcUrl;
    final connection = solana.Connection(solana.Cluster(Uri.parse(rpcUrl)));
    try {
      final signature = await PhantomTransactionSender(
        connection,
        _core,
      ).send(requested: requested, signed: signed);
      return {'signature': signature};
    } catch (e, s) {
      _core.logger.e(
        '[$runtimeType] send transaction error',
        error: e,
        stackTrace: s,
      );
      rethrow;
    } finally {
      connection.dispose();
    }
  }

  @override
  Future<void> disconnect() async {
    // await _checkInstalled();
    try {
      final disconnectUri = _phantomHelper?.buildDisconnectUri();
      await ReownCoreUtils.openURL(disconnectUri.toString());
    } catch (e, s) {
      final errorMessage = '${walletMetadata.metadata.name} disconnect error';
      _core.logger.e('[$runtimeType] $errorMessage', error: e, stackTrace: s);
      onPhantomError.broadcast(PhantomErrorEvent(-1, errorMessage));
      throw ThirdPartyWalletException(errorMessage, e, s);
    }
  }

  @override
  bool get isInstalled => _phantomWalletData?.installed ?? false;

  @override
  void completePhantomRequest({required String url}) async {
    final params = Uri.parse(url).queryParameters;
    final payload = await _phantomHelper!.decryptPayload(params);
    final phantomRequest = payload['phantomRequest'];
    _core.logger.d('[$runtimeType] completePhantomRequest, payload: $payload');

    switch (phantomRequest) {
      case 'connect':
        _onConnectPhantomWallet(payload);
        break;
      case 'disconnect':
        _onDisconnectPhantomWallet(payload);
        break;
      default:
        _onRequestResponse(payload);
        break;
    }
  }

  // Future<bool> _checkInstalled() async {
  //   if (!isInstalled) {
  //     throw ThirdPartyWalletNotInstalled(walletName: 'Phantom Wallet');
  //   }
  //   return true;
  // }

  Future<void> _onConnectPhantomWallet(Map<String, dynamic> payload) async {
    if (payload.containsKey('errorCode')) {
      final errorCode = int.parse(payload['errorCode']);
      final errorMessage = payload['errorMessage'];
      onPhantomError.broadcast(PhantomErrorEvent(errorCode, errorMessage));
      return;
    }

    final data = PhantomData.fromJson(payload).copyWith(
      chainId: _selectedChainId,
      peer: walletMetadata.copyWith(publicKey: await walletPublicKey),
      self: ConnectionMetadata(
        metadata: _metadata,
        publicKey: await dappPublicKey,
      ),
    );
    await _phantomHelper?.persistSession();
    onPhantomConnect.broadcast(PhantomConnectEvent(data));
    _core.logger.i(
      '[$runtimeType] _onConnectPhantomWallet ${jsonEncode(data.toJson())}',
    );
  }

  Future<void> _onDisconnectPhantomWallet(_) async {
    await _core.storage.delete(StorageConstants.phantomSession);
    return _phantomHelper?.resetSharedSecret();
  }

  void _onRequestResponse(Map<String, dynamic> payload) {
    final p = Map<String, dynamic>.from(payload)..remove('phantomRequest');
    _requestCompleter.complete(p);
  }
}
