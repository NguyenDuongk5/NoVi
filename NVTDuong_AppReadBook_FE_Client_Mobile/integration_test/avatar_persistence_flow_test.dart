import 'package:flutter_application_1/core/session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const email = String.fromEnvironment('E2E_AVATAR_EMAIL');
  const password = String.fromEnvironment('E2E_AVATAR_PASSWORD');
  const imagePath = String.fromEnvironment('E2E_AVATAR_FILE');

  testWidgets('avatar Local còn nguyên sau khi khởi tạo lại Session', (
    tester,
  ) async {
    final session = Session();
    await session.initialize();
    await session.register('NoVi Avatar E2E', email, password, password);
    await session.uploadAvatar(imagePath);
    final uploadedUrl = session.user?.avatar;
    expect(uploadedUrl, isNotNull);
    expect((await http.get(Uri.parse(uploadedUrl!))).statusCode, 200);

    final reopened = Session();
    await reopened.initialize();
    expect(reopened.user?.avatar, uploadedUrl);
    await reopened.refreshProfile();
    expect(reopened.user?.avatar, uploadedUrl);
  });
}
