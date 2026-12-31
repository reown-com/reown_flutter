import 'package:reown_appkit/modal/services/blockchain_service/i_blockchain_service.dart';
import 'package:reown_appkit/modal/services/blockchain_service/models/token_balance.dart';
import 'package:reown_appkit/reown_appkit.dart';

/// Matches the tokens with the networks of the modal. The selected network can
/// change at any time, but a token always belongs to the same one.
extension NetworkTokens on IReownAppKitModal {
  /// Whether [token] belongs to the selected network.
  bool isInSelectedNetwork(TokenBalance token) =>
      token.chainId != null && token.chainId == selectedChain?.chainId;

  /// The network of [token], which may not be the selected one.
  ReownAppKitModalNetworkInfo? networkOf(TokenBalance token) {
    if (isInSelectedNetwork(token)) return selectedChain;
    final chainId = token.chainId ?? '';
    if (!NamespaceUtils.isValidChainId(chainId)) return null;
    return ReownAppKitModalNetworks.getNetworkInfo(
      NamespaceUtils.getNamespaceFromChain(chainId),
      chainId,
    );
  }

  /// The tokens of [service] that belong to the selected network. The list may
  /// still be the one of the previous network.
  List<TokenBalance> cachedTokens(IBlockChainService service) => [
    ...?service.tokensList?.where(isInSelectedNetwork),
  ];

  /// The tokens of the selected network, requested if they aren't in [service].
  Future<List<TokenBalance>> loadTokens(IBlockChainService service) async {
    final cached = cachedTokens(service);
    if (cached.isNotEmpty) return cached;
    final chainId = selectedChain!.chainId;
    final namespace = NamespaceUtils.getNamespaceFromChain(chainId);
    final tokens = await service.getTokenBalance(
      address: session!.getAddress(namespace)!,
      caip2Chain: chainId,
    );
    return tokens.where((token) => token.chainId == chainId).toList();
  }
}
