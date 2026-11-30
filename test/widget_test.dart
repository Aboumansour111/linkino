import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:linkino/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Linkino dashboard loads in Persian', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const LinkinoApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('لینکینو'), findsOneWidget);
    expect(find.text('کوتاه‌کردن لینک جدید'), findsOneWidget);
  });
}
