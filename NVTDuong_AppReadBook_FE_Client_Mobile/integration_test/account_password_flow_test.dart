import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/session.dart';
import 'package:flutter_application_1/ui/account.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const email = String.fromEnvironment('E2E_ACCOUNT_EMAIL');
  const oldPassword = String.fromEnvironment('E2E_ACCOUNT_OLD_PASSWORD');
  const newPassword = String.fromEnvironment('E2E_ACCOUNT_NEW_PASSWORD');

  testWidgets('đổi mật khẩu trên Flutter Windows với backend thật', (
    tester,
  ) async {
    expect(email, isNotEmpty);
    expect(oldPassword, isNotEmpty);
    expect(newPassword, isNotEmpty);
    final session = Session();
    await session.initialize();
    await session.register('NoVi Account UI', email, oldPassword, oldPassword);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorSchemeSeed: const Color(0xFFE9588D)),
        home: ChangePasswordPage(session: session),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('change-current')),
      'sai-mat-khau',
    );
    await tester.enterText(find.byKey(const Key('change-new')), newPassword);
    await tester.enterText(
      find.byKey(const Key('change-confirm')),
      newPassword,
    );
    await tester.tap(find.byKey(const Key('change-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Mật khẩu hiện tại không chính xác.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('change-current')),
      oldPassword,
    );
    await tester.tap(find.byKey(const Key('change-submit')));
    await tester.pumpAndSettle();
    await session.logout();

    Object? oldLoginError;
    try {
      await session.login(email, oldPassword);
    } catch (error) {
      oldLoginError = error;
    }
    expect(oldLoginError, isNotNull);
    await session.login(email, newPassword);
    expect(session.authenticated, isTrue);
  });
}
