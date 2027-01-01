import 'package:chessever2/services/review_prompt_service.dart';
import 'package:chessever2/services/telegram_notification_service.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/review_prompt/direct_feedback_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Sends nothing until [online].
class _Relay extends Fake implements TelegramNotificationService {
  bool online = false;
  final sent = <String>[];

  @override
  Future<bool> sendDirectFeedbackNotification({
    required String feedback,
    required String source,
    required Object? sender,
    String? appVersion,
    String? platform,
    List<int>? pictureBytes,
    String? pictureFileName,
  }) async {
    if (online) sent.add(feedback);
    return online;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestDefaultBinaryMessenger messenger;

  setUp(() {
    messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(feedbackMediaPickerChannel, null);
  });

  test('reads a photo-library image from the native media picker', () async {
    messenger.setMockMethodCallHandler(feedbackMediaPickerChannel, (call) async {
      expect(call.method, 'pickImage');
      return <String, Object?>{
        'bytes': Uint8List.fromList(const [9, 8, 7]),
        'fileName': 'library.jpg',
      };
    });

    final picture = await pickFeedbackPicture();

    expect(picture?.fileName, 'library.jpg');
    expect(picture?.bytes, Uint8List.fromList(const [9, 8, 7]));
  });

  test('returns null when the photo library is cancelled', () async {
    messenger.setMockMethodCallHandler(feedbackMediaPickerChannel, (call) async {
      return null;
    });

    expect(await pickFeedbackPicture(), isNull);
  });

  test('maps a native permission denial', () async {
    messenger.setMockMethodCallHandler(feedbackMediaPickerChannel, (call) async {
      throw PlatformException(code: 'PERMISSION_DENIED');
    });

    expect(
      pickFeedbackPicture(),
      throwsA(isA<FeedbackPicturePermissionDeniedException>()),
    );
  });

  test('rejects pictures larger than 8 MB', () async {
    messenger.setMockMethodCallHandler(feedbackMediaPickerChannel, (call) async {
      return <String, Object?>{
        'bytes': Uint8List(8 * 1024 * 1024 + 1),
        'fileName': 'huge.jpg',
      };
    });

    expect(pickFeedbackPicture(), throwsA(isA<FeedbackPictureTooLargeException>()));
  });

  testWidgets('feedback that could not be sent is still there', (tester) async {
    PackageInfo.setMockInitialValues(
      appName: 'ChessEver',
      packageName: 'com.chessever',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    final relay = _Relay();
    final service = ReviewPromptService(notifications: relay);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Scaffold(
              body: TextButton(
                onPressed: () => service.showDirectFeedback(context: context),
                child: const Text('Feedback'),
              ),
            );
          },
        ),
      ),
    );
    Future<void> open() async {
      await tester.tap(find.text('Feedback'));
      await tester.pumpAndSettle();
    }

    Future<void> send() async {
      await tester.tap(find.text('Send'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle(const Duration(seconds: 1));
    }

    await open();
    await tester.enterText(find.byType(TextField), 'The board is stuck');
    await tester.pump();
    await send();
    expect(relay.sent, isEmpty);

    await open();
    expect(find.text('The board is stuck'), findsOneWidget);
    relay.online = true;
    await send();
    expect(relay.sent, ['The board is stuck']);

    await open();
    expect(find.text('The board is stuck'), findsNothing);
  });
}
