import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/repository/authentication/auth_repository.dart';
import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/repository/authentication/model/auth_state.dart';
import 'package:chessever2/widgets/profile_avatar_editor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final _user = AppUser(
  id: 'photo-owner',
  displayName: 'Published Author',
  avatarUrl: 'https://example.com/oauth.jpg',
  createdAt: DateTime(2026),
);

class _Auth extends AuthController {
  @override
  Future<AppAuthState> build() async => AppAuthState.authenticated(_user);
  void replacePhoto(String url) {
    state = AsyncData(
      AppAuthState.authenticated(_user.copyWith(avatarUrl: url)),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'photo observer updates without changing existing account identity equality',
    () async {
      final container = ProviderContainer(
        overrides: [authStateProvider.overrideWith(_Auth.new)],
      );
      addTearDown(container.dispose);
      final keep = container.listen(profileAvatarUrlProvider, (_, __) {});
      addTearDown(keep.close);
      await container.read(authStateProvider.future);
      expect(
        container.read(profileAvatarUrlProvider),
        'https://example.com/oauth.jpg',
      );
      (container.read(authStateProvider.notifier) as _Auth).replacePhoto(
        'https://example.com/new.jpg',
      );
      expect(
        container.read(profileAvatarUrlProvider),
        'https://example.com/new.jpg',
      );
      expect(_user.copyWith(avatarUrl: 'https://example.com/new.jpg'), _user);
    },
  );

  const mediaChannel = MethodChannel('com.chessever/media_picker');

  test('cancelling gallery selection preserves the OAuth photo', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(mediaChannel, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(mediaChannel, null));
    final container = ProviderContainer(
      overrides: [authStateProvider.overrideWith(_Auth.new)],
    );
    addTearDown(container.dispose);
    await container.read(authStateProvider.future);
    expect(await container.read(profileAvatarPickerProvider)(), isNull);
    expect(container.read(profileAvatarUrlProvider), _user.avatarUrl);
  });
}
