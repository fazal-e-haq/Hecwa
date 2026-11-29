import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Cross-platform Firebase Authentication service (Android + Flutter Web).
/// Follows google_sign_in 7.x safe initialization & logout rules.
class AuthService {
  AuthService({FirebaseAuth? auth}) : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;
  bool _googleInitialized = false;

  Stream<User?> get authStateChanges => _auth.authStateChanges();
  User? get currentUser => _auth.currentUser;

  static const String _webServerClientId =
      '5909863810-cce4ggle5mtg839aqje1v7tndj8qh8sk.apps.googleusercontent.com';

  Future<void> _ensureGoogleInitialized() async {
    if (kIsWeb || _googleInitialized) return;
    await GoogleSignIn.instance.initialize(serverClientId: _webServerClientId);
    _googleInitialized = true;
  }

  /// Signs in with Google using popup on Web and native GoogleSignIn 7.x on Android.
  Future<UserCredential> signInWithGoogle() async {
    if (kIsWeb) {
      final provider = GoogleAuthProvider();
      provider.setCustomParameters({'prompt': 'select_account'});
      return _auth.signInWithPopup(provider);
    }

    await _ensureGoogleInitialized();
    final googleUser = await GoogleSignIn.instance.authenticate();
    final googleAuth = googleUser.authentication;
    final credential = GoogleAuthProvider.credential(
      idToken: googleAuth.idToken,
    );
    return _auth.signInWithCredential(credential);
  }

  /// Zero-friction anonymous login powering Guest mode and Flutter Web Try Demo.
  Future<UserCredential> signInAnonymously() {
    return _auth.signInAnonymously();
  }

  /// Platform-safe sign out (avoids calling GoogleSignIn.signOut on Web).
  Future<void> signOut() async {
    if (!kIsWeb && _googleInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        // Ignore if user originally signed in anonymously.
      }
    }
    await _auth.signOut();
  }
}
