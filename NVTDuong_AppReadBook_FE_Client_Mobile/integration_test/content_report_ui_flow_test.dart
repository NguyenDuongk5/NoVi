import 'package:flutter/material.dart';
import 'package:flutter_application_1/core/api.dart';
import 'package:flutter_application_1/core/session.dart';
import 'package:flutter_application_1/ui/screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const email = String.fromEnvironment('E2E_REPORT_EMAIL');
  const password = String.fromEnvironment('E2E_REPORT_PASSWORD');

  Future<void> fillAndSubmit(WidgetTester tester, String description) async {
    await tester.tap(find.byKey(const Key('report-reason')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vi phạm bản quyền').last);
    await tester.enterText(
      find.byKey(const Key('report-description')),
      description,
    );
    await tester.tap(find.byKey(const Key('submit-report')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  Future<void> reportNovel(
    WidgetTester tester,
    Session session,
    String novelId,
    String marker,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorSchemeSeed: const Color(0xFFE9588D)),
        home: NovelDetailPage(session: session, novelId: novelId),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Tùy chọn'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Báo cáo'));
    await tester.pumpAndSettle();
    await fillAndSubmit(tester, marker);
    expect(
      find.text('Đã gửi báo cáo để quản trị viên xem xét.'),
      findsOneWidget,
    );
  }

  testWidgets('Flutter gửi báo cáo chương, truyện và chặn báo cáo trùng', (
    tester,
  ) async {
    final session = Session();
    await session.initialize();
    await session.register('NoVi Report UI', email, password, password);

    final chapters = [
      chapterForTest(
        '93000000-0000-0000-0000-000000000003',
        1,
        'Khoảng cách trên trang giấy',
      ),
      chapterForTest(
        '93000000-0000-0000-0000-000000000004',
        2,
        'Dấu trang cuối buổi',
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorSchemeSeed: const Color(0xFFE9588D)),
        home: ReaderPage(session: session, chapters: chapters, index: 0),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('report-chapter')));
    await tester.pumpAndSettle();
    await fillAndSubmit(tester, 'E2E_CHAPTER_ACCEPT');

    await tester.tap(find.byKey(const Key('report-chapter')));
    await tester.pumpAndSettle();
    await fillAndSubmit(tester, 'E2E_DUPLICATE');
    expect(
      find.text('Bạn đã báo cáo nội dung này và báo cáo đang chờ xử lý.'),
      findsOneWidget,
    );
    expect(find.text('E2E_DUPLICATE'), findsOneWidget);
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();

    await reportNovel(
      tester,
      session,
      '91000000-0000-0000-0000-000000000007',
      'E2E_NOVEL_REJECT',
    );
    await reportNovel(
      tester,
      session,
      '91000000-0000-0000-0000-000000000008',
      'E2E_NOVEL_ACCEPT',
    );
  });
}

ChapterInfo chapterForTest(String id, int number, String title) =>
    ChapterInfo.from({
      'chapterId': id,
      'chapterNumber': number,
      'title': title,
    });
