import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/core/api.dart';
import 'package:flutter_application_1/core/session.dart';
import 'package:flutter_application_1/ui/account.dart';

class FakeAccountSession extends Session {
  int changeCalls = 0;
  int requestCalls = 0;
  int resetCalls = 0;
  Object? changeError;
  Object? resetError;
  Completer<void>? pendingChange;

  @override
  Future<void> changePassword(
    String currentPassword,
    String newPassword,
    String confirmNewPassword,
  ) {
    changeCalls++;
    if (changeError != null) return Future.error(changeError!);
    return pendingChange?.future ?? Future.value();
  }

  @override
  Future<void> requestPasswordReset(String email) async {
    requestCalls++;
  }

  @override
  Future<void> resetPassword(
    String email,
    String otp,
    String newPassword,
    String confirmNewPassword,
  ) {
    resetCalls++;
    if (resetError != null) return Future.error(resetError!);
    return Future.value();
  }
}

Widget app(Widget child) => MaterialApp(
  theme: ThemeData(colorSchemeSeed: const Color(0xFFE9588D)),
  home: child,
);

void main() {
  testWidgets('đổi mật khẩu kiểm tra xác nhận và lỗi mật khẩu hiện tại', (
    tester,
  ) async {
    final session = FakeAccountSession();
    await tester.pumpWidget(app(ChangePasswordPage(session: session)));
    await tester.enterText(find.byKey(const Key('change-current')), 'old-pass');
    await tester.enterText(find.byKey(const Key('change-new')), 'new-pass-123');
    await tester.enterText(
      find.byKey(const Key('change-confirm')),
      'khac-mat-khau',
    );
    await tester.tap(find.byKey(const Key('change-submit')));
    await tester.pump();
    expect(find.text('Mật khẩu xác nhận không khớp.'), findsOneWidget);
    expect(session.changeCalls, 0);

    session.changeError = ApiException(
      400,
      'Mật khẩu hiện tại không chính xác.',
    );
    await tester.enterText(
      find.byKey(const Key('change-confirm')),
      'new-pass-123',
    );
    await tester.tap(find.byKey(const Key('change-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Mật khẩu hiện tại không chính xác.'), findsOneWidget);
    expect(session.changeCalls, 1);
  });

  testWidgets('đổi mật khẩu khóa gửi lặp', (tester) async {
    final session = FakeAccountSession()..pendingChange = Completer<void>();
    await tester.pumpWidget(app(ChangePasswordPage(session: session)));
    await tester.enterText(find.byKey(const Key('change-current')), 'old-pass');
    await tester.enterText(find.byKey(const Key('change-new')), 'new-pass-123');
    await tester.enterText(
      find.byKey(const Key('change-confirm')),
      'new-pass-123',
    );
    await tester.tap(find.byKey(const Key('change-submit')));
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('change-submit')),
      warnIfMissed: false,
    );
    expect(session.changeCalls, 1);
    session.pendingChange!.completeError(ApiException(400, 'Thử lại'));
    await tester.pumpAndSettle();
  });

  testWidgets('quên mật khẩu dùng thông báo chung và kiểm tra OTP', (
    tester,
  ) async {
    final session = FakeAccountSession();
    await tester.pumpWidget(app(ForgotPasswordPage(session: session)));
    await tester.enterText(find.byKey(const Key('forgot-email')), 'sai-email');
    await tester.tap(find.byKey(const Key('forgot-request')));
    await tester.pump();
    expect(find.text('Email không đúng định dạng.'), findsOneWidget);
    expect(session.requestCalls, 0);

    await tester.enterText(
      find.byKey(const Key('forgot-email')),
      'reader@novi.test',
    );
    await tester.tap(find.byKey(const Key('forgot-request')));
    await tester.pumpAndSettle();
    expect(session.requestCalls, 1);
    expect(
      find.textContaining('Nếu email tồn tại, mã OTP đã được gửi'),
      findsOneWidget,
    );

    await tester.enterText(find.byKey(const Key('forgot-otp')), '123');
    await tester.enterText(
      find.byKey(const Key('forgot-password')),
      'new-pass-123',
    );
    await tester.enterText(
      find.byKey(const Key('forgot-confirm')),
      'new-pass-123',
    );
    await tester.tap(find.byKey(const Key('forgot-reset')));
    await tester.pump();
    expect(find.text('OTP phải gồm đúng 6 chữ số.'), findsOneWidget);
    expect(session.resetCalls, 0);
  });

  testWidgets('OTP sai giữ dữ liệu để thử lại', (tester) async {
    final session = FakeAccountSession()
      ..resetError = ApiException(400, 'Mã OTP không hợp lệ hoặc đã hết hạn.');
    await tester.pumpWidget(app(ForgotPasswordPage(session: session)));
    await tester.enterText(
      find.byKey(const Key('forgot-email')),
      'reader@novi.test',
    );
    await tester.tap(find.byKey(const Key('forgot-request')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('forgot-otp')), '123456');
    await tester.enterText(
      find.byKey(const Key('forgot-password')),
      'new-pass-123',
    );
    await tester.enterText(
      find.byKey(const Key('forgot-confirm')),
      'new-pass-123',
    );
    await tester.tap(find.byKey(const Key('forgot-reset')));
    await tester.pumpAndSettle();
    expect(find.text('Mã OTP không hợp lệ hoặc đã hết hạn.'), findsOneWidget);
    expect(find.text('123456'), findsOneWidget);
    expect(session.resetCalls, 1);
  });
}
