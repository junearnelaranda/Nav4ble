import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'profile_picture.dart';

class AuthResult {
  const AuthResult({
    required this.isSuccess,
    this.message,
    this.needsConfirmation = false,
  });

  final bool isSuccess;
  final String? message;
  final bool needsConfirmation;
}

class NavAbleUser {
  const NavAbleUser({
    required this.fullName,
    required this.email,
    this.profileImageBytes,
  });

  final String fullName;
  final String email;
  final Uint8List? profileImageBytes;
}

/// Supabase authentication and account operations shared by NavAble screens.
class AuthService {
  final SupabaseClient supabase = Supabase.instance.client;

  GoTrueClient get _auth => supabase.auth;
  // The signed-in user's profile picture, loaded once from their profile.
  static Uint8List? _profileImageBytes;
  static String? _profileImageOwner;

  // SIGN UP
  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String firstName,
    required String lastName,
  }) async {
    googleSignInPending = false;
    return await supabase.auth.signUp(
      email: email.trim(),
      password: password,
      data: {'first_name': firstName.trim(), 'last_name': lastName.trim()},
    );
  }

  // LOGIN
  Future<AuthResponse> login({
    required String email,
    required String password,
  }) async {
    googleSignInPending = false;
    return await supabase.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
  }

  /// True from opening Google until it sends the user back signed in, so the
  /// app knows to leave the account screens (see main.dart).
  static bool googleSignInPending = false;

  /// Where Supabase sends the user back to after Google or an email link.
  static String get _redirectTo =>
      kIsWeb ? Uri.base.origin : 'navable://auth-callback/';

  /// Opens Google's sign-in page. Works for new and existing accounts.
  /// Success here means the page opened, not that the user is signed in yet.
  Future<AuthResult> signInWithGoogle() async {
    try {
      if (await _googleEnabled() == false) {
        return const AuthResult(
          isSuccess: false,
          message:
              'Google sign-in is not available yet. Use your email instead.',
        );
      }
      googleSignInPending = true;
      final opened = await _auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: _redirectTo,
        // Lets people choose the account instead of reusing the last one.
        queryParams: const {'prompt': 'select_account'},
      );
      if (opened) return const AuthResult(isSuccess: true);
    } catch (_) {
      // Handled below: nothing opened.
    }
    googleSignInPending = false;
    return const AuthResult(
      isSuccess: false,
      message: 'Could not open Google. Check your connection and try again.',
    );
  }

  /// Whether Google is switched on in Supabase, or null when that could not
  /// be checked. Without this, a switched-off provider opens a raw error page.
  Future<bool?> _googleEnabled() async {
    const url = String.fromEnvironment('SUPABASE_URL');
    const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
    try {
      final response = await http
          .get(Uri.parse('$url/auth/v1/settings'), headers: {'apikey': key})
          .timeout(const Duration(seconds: 6));
      return response.statusCode == 200 ? googleEnabledIn(response.body) : null;
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  static bool? googleEnabledIn(String settings) {
    try {
      final body = jsonDecode(settings);
      final external = body is Map ? body['external'] : null;
      final google = external is Map ? external['google'] : null;
      return google is bool ? google : null;
    } on FormatException {
      return null;
    }
  }

  /// What to tell the user when coming back from Google or an email link
  /// failed. Null for errors that have nothing to do with that.
  static String? redirectErrorMessage(Object error) {
    if (error is! AuthException || error.code == null) return null;
    if (error.statusCode == 'otp_expired') {
      return 'That email link has expired. Request a new one.';
    }
    if (error.code == 'access_denied' && error.statusCode == null) {
      return 'Google sign-in was cancelled.';
    }
    if (const {
      'access_denied',
      'server_error',
      'invalid_request',
      'temporarily_unavailable',
    }.contains(error.code)) {
      return 'Could not sign in with Google. Try again, or use your email.';
    }
    return null;
  }

  // LOGOUT
  Future<void> logout() async {
    googleSignInPending = false;
    await supabase.auth.signOut();
    _profileImageBytes = null;
    _profileImageOwner = null;
  }

  /// Loads the saved profile picture (`user_profiles.profile_picture`).
  /// Returns true when it changed what the app should show.
  Future<bool> loadProfilePicture() async {
    final user = _auth.currentUser;
    if (user == null || _profileImageOwner == user.id) return false;
    try {
      final row = await supabase
          .from('user_profiles')
          .select('profile_picture')
          .eq('user_id', user.id)
          .maybeSingle();
      _profileImageBytes = ProfilePicture.decode(
        row?['profile_picture'] as String?,
      );
      _profileImageOwner = user.id;
      return true;
    } catch (_) {
      return false; // Offline: initials for now, try again next start.
    }
  }

  // GET CURRENT USER
  User? getCurrentUser() => supabase.auth.currentUser;

  // CHECK IF LOGGED IN
  bool isLoggedIn() => supabase.auth.currentSession != null;

  NavAbleUser? get currentUser {
    final user = _auth.currentUser;
    if (user == null) return null;
    final metadata = user.userMetadata ?? {};
    final fullName = [metadata['first_name'], metadata['last_name']]
        .whereType<String>()
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .join(' ');
    final legacyName = (metadata['full_name'] as String?)?.trim() ?? '';
    return NavAbleUser(
      fullName: fullName.isNotEmpty
          ? fullName
          : legacyName.isNotEmpty
          ? legacyName
          : user.email?.split('@').first ?? 'NavAble user',
      email: user.email ?? '',
      // Never show a picture that belongs to a previous account.
      profileImageBytes: _profileImageOwner == user.id
          ? _profileImageBytes
          : null,
    );
  }

  /// Same rule for creating an account and for resetting a password.
  static const minPasswordLength = 8;

  static bool isValidEmail(String email) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email.trim());

  Future<AuthResult> register({
    required String fullName,
    required String email,
    required String password,
    required String confirmPassword,
  }) async {
    if (password != confirmPassword) {
      return const AuthResult(
        isSuccess: false,
        message: 'The passwords do not match.',
      );
    }
    try {
      final nameParts = fullName.trim().split(RegExp(r'\s+'));
      final response = await signUp(
        email: email,
        password: password,
        firstName: nameParts.first,
        lastName: nameParts.skip(1).join(' '),
      );
      if (response.session == null) {
        return const AuthResult(
          isSuccess: true,
          needsConfirmation: true,
          message:
              'A confirmation email has been sent to your email address. '
              "Please check your Inbox. If you don't see it, kindly check "
              'your Spam or Junk folder.',
        );
      }
      return const AuthResult(isSuccess: true);
    } on AuthException catch (error) {
      return AuthResult(isSuccess: false, message: messageFor(error));
    }
  }

  Future<String> resetPassword(String email) async {
    if (!isValidEmail(email)) return 'Enter a valid email address.';
    try {
      await _auth.resetPasswordForEmail(email.trim(), redirectTo: _redirectTo);
      return 'If an account exists for that email, a reset link has been sent.';
    } on AuthException catch (error) {
      return messageFor(error);
    }
  }

  Future<AuthResult> updateProfile({
    required String fullName,
    required String email,
    required Uint8List? profileImageBytes,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      return const AuthResult(isSuccess: false, message: 'Sign in first.');
    }
    try {
      final nameParts = fullName.trim().split(RegExp(r'\s+'));
      await _auth.updateUser(
        UserAttributes(
          email: email.trim().toLowerCase() == user.email?.toLowerCase()
              ? null
              : email.trim(),
          data: {
            'first_name': nameParts.first,
            'last_name': nameParts.skip(1).join(' '),
            'full_name': fullName.trim(),
          },
        ),
      );
      if (!identical(profileImageBytes, currentUser?.profileImageBytes)) {
        // A new photo, or the photo was removed (null).
        final stored = profileImageBytes == null
            ? null
            : await ProfilePicture.encode(profileImageBytes);
        if (profileImageBytes != null && stored == null) {
          return const AuthResult(
            isSuccess: false,
            message: 'That photo could not be used. Try another one.',
          );
        }
        await supabase
            .from('user_profiles')
            .update({'profile_picture': stored})
            .eq('user_id', user.id);
        _profileImageBytes = ProfilePicture.decode(stored);
        _profileImageOwner = user.id;
      }
      return const AuthResult(isSuccess: true);
    } on AuthException catch (error) {
      return AuthResult(isSuccess: false, message: messageFor(error));
    } on PostgrestException {
      return const AuthResult(
        isSuccess: false,
        message: 'Your name was saved, but the photo could not be. Try again.',
      );
    }
  }

  static String messageFor(AuthException error) {
    final message = error.message.toLowerCase();
    if (message.contains('invalid login credentials')) {
      return 'Email or password is incorrect.';
    }
    if (message.contains('email not confirmed')) {
      return 'Confirm your email address before signing in.';
    }
    if (message.contains('already registered')) {
      return 'An account already uses this email.';
    }
    return error.message;
  }
}
