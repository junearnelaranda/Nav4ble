import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:navable/services/auth_service.dart';
import 'package:navable/widgets/google_button.dart';
import 'package:navable/widgets/website_help_notice.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('googleEnabledIn', () {
    test('reads the provider switch from the auth settings', () {
      expect(
        AuthService.googleEnabledIn('{"external":{"google":true}}'),
        isTrue,
      );
      expect(
        AuthService.googleEnabledIn('{"external":{"google":false}}'),
        isFalse,
      );
    });

    test('is unknown when the answer is not usable', () {
      expect(AuthService.googleEnabledIn('not json'), isNull);
      expect(AuthService.googleEnabledIn('{}'), isNull);
      expect(AuthService.googleEnabledIn('[]'), isNull);
    });
  });

  group('redirectErrorMessage', () {
    test('a cancelled Google screen says so', () {
      expect(
        AuthService.redirectErrorMessage(
          const AuthException('The user denied access', code: 'access_denied'),
        ),
        'Google sign-in was cancelled.',
      );
    });

    test('an expired email link is not blamed on Google', () {
      expect(
        AuthService.redirectErrorMessage(
          const AuthException(
            'Email link is invalid or has expired',
            code: 'access_denied',
            statusCode: 'otp_expired',
          ),
        ),
        'That email link has expired. Request a new one.',
      );
    });

    test('other redirect failures ask to try again', () {
      for (final code in ['server_error', 'invalid_request']) {
        expect(
          AuthService.redirectErrorMessage(
            AuthException('Database error saving new user', code: code),
          ),
          'Could not sign in with Google. Try again, or use your email.',
        );
      }
    });

    test('unrelated errors stay quiet', () {
      expect(AuthService.redirectErrorMessage(Exception('offline')), isNull);
      expect(
        AuthService.redirectErrorMessage(const AuthException('refresh failed')),
        isNull,
      );
    });
  });

  testWidgets('the Google button calls back, and is off while loading', (
    tester,
  ) async {
    var taps = 0;
    Widget app(bool loading) => MaterialApp(
      home: Scaffold(
        body: GoogleButton(
          label: 'Sign Up with Google',
          isLoading: loading,
          onPressed: () => taps++,
        ),
      ),
    );
    await tester.pumpWidget(app(false));
    await tester.tap(find.text('Sign Up with Google'));
    expect(taps, 1);

    await tester.pumpWidget(app(true));
    await tester.tap(find.byType(OutlinedButton));
    expect(taps, 1);
  });

  testWidgets('the help box opens the website contact section', (tester) async {
    Uri? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WebsiteHelpNotice(
            title: 'Need help signing up?',
            open: (uri) async {
              opened = uri;
              return true;
            },
          ),
        ),
      ),
    );
    await tester.tap(find.byType(WebsiteHelpNotice));
    await tester.pump();
    expect(opened.toString(), 'https://navable.pages.dev/#contact');
    expect(find.textContaining('1-800'), findsNothing);
  });

  testWidgets('the help box gives the address when nothing can open it', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WebsiteHelpNotice(
            title: 'Need help signing up?',
            open: (_) async => false,
          ),
        ),
      ),
    );
    await tester.tap(find.byType(WebsiteHelpNotice));
    await tester.pump();
    expect(
      find.text('Visit navable.pages.dev and choose Contact.'),
      findsOneWidget,
    );
  });
}
