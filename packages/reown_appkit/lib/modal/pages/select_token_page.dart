import 'package:cached_network_image/cached_network_image.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';

import 'package:reown_appkit/modal/constants/key_constants.dart';
import 'package:reown_appkit/modal/constants/style_constants.dart';
import 'package:reown_appkit/modal/services/blockchain_service/i_blockchain_service.dart';
import 'package:reown_appkit/modal/services/blockchain_service/models/token_balance.dart';
import 'package:reown_appkit/modal/services/explorer_service/i_explorer_service.dart';
import 'package:reown_appkit/modal/utils/display_amount.dart';
import 'package:reown_appkit/modal/utils/network_tokens.dart';
import 'package:reown_appkit/modal/widgets/navigation/navbar.dart';
import 'package:reown_appkit/modal/widgets/modal_provider.dart';
import 'package:reown_appkit/modal/widgets/icons/rounded_icon.dart';
import 'package:reown_appkit/modal/widgets/lists/list_items/account_list_item.dart';
import 'package:reown_appkit/modal/widgets/widget_stack/i_widget_stack.dart';
import 'package:reown_appkit/reown_appkit.dart';

class SelectTokenPage extends StatefulWidget {
  const SelectTokenPage({this.overrideTokens = const []})
    : super(key: KeyConstants.selectTokenPage);
  final List<TokenBalance> overrideTokens;

  @override
  State<SelectTokenPage> createState() => _SelectTokenPageState();
}

class _SelectTokenPageState extends State<SelectTokenPage> {
  IBlockChainService get _blockchainService => GetIt.I<IBlockChainService>();
  IWidgetStack get _widgetStack => GetIt.I<IWidgetStack>();

  List<TokenBalance> _tokens = [];

  IReownAppKitModal? _appKitModal;

  /// The network of the tokens.
  String? _chainId;

  bool get _hasOverrideTokens => widget.overrideTokens.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _tokens = [...widget.overrideTokens];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final appKitModal = ModalProvider.of(context).instance;
    if (_hasOverrideTokens || appKitModal == _appKitModal) return;
    _appKitModal?.removeListener(_onModalChange);
    _appKitModal = appKitModal..addListener(_onModalChange);
    _loadTokens();
  }

  @override
  void dispose() {
    _appKitModal?.removeListener(_onModalChange);
    super.dispose();
  }

  void _onModalChange() {
    if (_appKitModal!.selectedChain?.chainId == _chainId) return;
    setState(() => _tokens = []);
    _loadTokens();
  }

  Future<void> _loadTokens() async {
    final appKitModal = _appKitModal!;
    final chainId = _chainId = appKitModal.selectedChain?.chainId;
    if (chainId == null) return;
    var tokens = <TokenBalance>[];
    try {
      tokens = await appKitModal.loadTokens(_blockchainService);
    } catch (_) {
      // Without tokens there is nothing to select
    }
    // The network may have changed in the meantime
    if (!mounted || chainId != _chainId) return;
    setState(() => _tokens = tokens);
  }

  @override
  Widget build(BuildContext context) {
    final themeColors = ReownAppKitModalTheme.colorsOf(context);
    final themeData = ReownAppKitModalTheme.getDataOf(context);
    final radiuses = ReownAppKitModalTheme.radiusesOf(context);
    final appKitModal = ModalProvider.of(context).instance;
    return ModalNavbar(
      title: 'Select token',
      safeAreaLeft: true,
      safeAreaRight: true,
      safeAreaBottom: false,
      divider: false,
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: kPadding12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Text(
                'Your tokens',
                style: themeData.textStyles.paragraph400.copyWith(
                  color: themeColors.foreground200,
                ),
              ),
            ),
            ..._tokens.mapIndexed((index, token) {
              return AccountListItem(
                padding: const EdgeInsets.all(0.0),
                backgroundColor: WidgetStatePropertyAll(Colors.transparent),
                iconWidget: Padding(
                  padding: const EdgeInsets.only(left: kPadding6),
                  child: Stack(
                    children: [
                      (_tokens[index].iconUrl ?? '').isEmpty
                          ? RoundedIcon(
                              assetPath: 'lib/modal/assets/icons/coin.svg',
                              assetColor: themeColors.inverse100,
                              borderRadius: radiuses.isSquare() ? 0.0 : null,
                            )
                          : ClipRRect(
                              borderRadius: radiuses.isSquare()
                                  ? BorderRadius.zero
                                  : BorderRadius.circular(34),
                              child: CachedNetworkImage(
                                imageUrl: _tokens[index].iconUrl!,
                                height: 38,
                                width: 38,
                                errorWidget: (context, url, error) {
                                  return RoundedIcon(
                                    assetPath:
                                        'lib/modal/assets/icons/coin.svg',
                                    assetColor: themeColors.inverse100,
                                    borderRadius: radiuses.isSquare()
                                        ? 0.0
                                        : null,
                                  );
                                },
                              ),
                            ),
                      Positioned(
                        bottom: 0,
                        right: 0,
                        child: Container(
                          decoration: BoxDecoration(
                            color: themeColors.background150,
                            borderRadius: BorderRadius.all(
                              Radius.circular(30.0),
                            ),
                          ),
                          padding: const EdgeInsets.all(1.0),
                          clipBehavior: Clip.antiAlias,
                          child: RoundedIcon(
                            imageUrl: GetIt.I<IExplorerService>().getChainIcon(
                              appKitModal.networkOf(token),
                            ),
                            padding: 2.0,
                            size: 15.0,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                title: _tokens[index].name ?? '',
                titleStyle: themeData.textStyles.paragraph500.copyWith(
                  color: themeColors.foreground100,
                ),
                subtitle:
                    '${DisplayAmount.tokenBalance(_tokens[index].quantity?.numeric)} ${_tokens[index].symbol ?? ''}',
                subtitleStyle: themeData.textStyles.small400.copyWith(
                  color: themeColors.foreground200,
                ),
                trailing: Row(
                  children: [
                    Text(
                      DisplayAmount.fiat(_tokens[index].value),
                      style: themeData.textStyles.paragraph500.copyWith(
                        color: themeColors.foreground100,
                      ),
                    ),
                    SizedBox.square(dimension: kPadding6),
                  ],
                ),
                onTap: () {
                  _blockchainService.selectSendToken(token);
                  _widgetStack.pop();
                },
              );
            }),
            SizedBox.square(
              dimension: MediaQuery.of(context).padding.bottom + kPadding6,
            ),
          ],
        ),
      ),
    );
  }
}
