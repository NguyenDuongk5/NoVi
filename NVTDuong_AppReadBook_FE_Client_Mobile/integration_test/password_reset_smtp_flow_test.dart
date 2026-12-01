import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/api.dart';
import 'package:flutter_application_1/core/session.dart';
import 'package:flutter_application_1/ui/account.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

Future<String> otpFromMail(String path, String email) async {
  final deadline = DateTime.now().add(const Duration(seconds: 15));
  while (DateTime.now().isBefore(deadline)) {
    final text = (await File(path).readAsString()).replaceAll('\r\n', '\n');
    final messages = text.split('---------- MESSAGE FOLLOWS ----------');
    for (final message in messages.reversed) {
      if (!message.contains('To: $email')) continue;
      final bodyStart = message.indexOf('\n\n');
      final bodyEnd = message.indexOf('------------ END MESSAGE ------------');
      if (bodyStart < 0 || bodyEnd < bodyStart) continue;
      final encoded = message
          .substring(bodyStart + 2, bodyEnd)
          .replaceAll(RegExp(r'\s+'), '');
      final body = utf8.decode(base64Decode(encoded));
      final match = RegExp(r'\b\d{6}\b').firstMatch(body);
      if (match != null) return match.group(0)!;
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  throw TimeoutException('Không nhận được OTP từ SMTP catcher.');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const email = String.fromEnvironment('E2E_RESET_EMAIL');
  const oldPassword = String.fromEnvironment('E2E_RESET_OLD_PASSWORD');
  const newPassword = String.fromEnvironment('E2E_RESET_NEW_PASSWORD');
  const smtpLog = String.fromEnvironment('E2E_SMTP_LOG');

  testWidgets('quên mật khẩu nhận OTP thật trên Flutter Windows', (
    tester,
  ) async {
    expect([
      email,
      oldPassword,
      newPassword,
      smtpLog,
    ], everyElement(isNotEmpty));
    final session = Session();
    await session.initialize();
    await session.register('NoVi Reset UI', email, oldPassword, oldPassword);
    await session.logout();

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorSchemeSeed: const Color(0xFFE9588D)),
        home: ForgotPasswordPage(session: session),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('forgot-email')), email);
    await tester.tap(find.byKey(const Key('forgot-request')));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Nếu email tồn tại, mã OTP đã được gửi'),
      findsOneWidget,
    );
    final otp = await otpFromMail(smtpLog, email);

    await tester.enterText(find.byKey(const Key('forgot-otp')), '000000');
    await tester.enterText(
      find.byKey(const Key('forgot-password')),
      newPassword,
    );
    await tester.enterText(
      find.byKey(const Key('forgot-confirm')),
      newPassword,
    );
    await tester.tap(find.byKey(const Key('forgot-reset')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Mã OTP không hợp lệ hoặc đã hết hạn.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('forgot-otp')), otp);
    await tester.tap(find.byKey(const Key('forgot-reset')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    Object? oldLoginError;
    try {
      await session.login(email, oldPassword);
    } catch (error) {
      oldLoginError = error;
    }
    expect(oldLoginError, isA<ApiException>());
    await session.login(email, newPassword);
    expect(session.authenticated, isTrue);

    Object? reusedError;
    try {
      await session.resetPassword(
        email,
        otp,
        'Another-Password-3!',
        'Another-Password-3!',
      );
    } catch (error) {
      reusedError = error;
    }
    expect(reusedError, isA<ApiException>());
    expect((reusedError! as ApiException).status, 400);
  });
}
