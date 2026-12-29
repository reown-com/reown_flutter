import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:reown_walletkit_wallet/dependencies/bottom_sheet/bottom_sheet_listener.dart';
import 'package:reown_walletkit_wallet/dependencies/bottom_sheet/bottom_sheet_service.dart';
import 'package:reown_walletkit_wallet/dependencies/bottom_sheet/i_bottom_sheet_service.dart';
import 'package:reown_walletkit_wallet/theme/app_theme.dart';

void main() {
  tearDown(() => GetIt.I.reset());

  testWidgets('shows a sheet queued before the listener is mounted',
      (tester) async {
    final service = BottomSheetService();
    GetIt.I.registerSingleton<IBottomSheetService>(service);
    service.queueBottomSheet(widget: const Text('pending request'));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const BottomSheetListener(child: SizedBox.shrink()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('pending request'), findsOneWidget);
  });
}
