import 'package:firebase_auth/firebase_auth.dart';

/// Cross-platform Firebase Authentication service (Email/Password + Anonymous Demo).
class AuthService {
  AuthService({FirebaseAuth? auth}) : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;

  Stream<User?> get authStateChanges => _auth.authStateChanges();
  User? get currentUser => _auth.currentUser;

  Future<UserCredential> signInWithEmail(String email, String password) =>
      _auth.signInWithEmailAndPassword(email: email.trim(), password: password);

  Future<UserCredential> createEmailAccount(
    String email,
    String password, {
    String? familyName,
  }) async {
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final trimmedName = familyName?.trim() ?? '';
    if (trimmedName.isNotEmpty) {
      try {
        await cred.user?.updateDisplayName(trimmedName);
      } catch (_) {
        // Non-fatal: family name is also persisted locally in SharedPreferences.
      }
    }
    return cred;
  }

  Future<void> sendResetEmail(String email) =>
      _auth.sendPasswordResetEmail(email: email.trim());

  /// Zero-friction anonymous login powering Guest mode and Try Demo.
  Future<UserCredential> signInAnonymously() {
    return _auth.signInAnonymously();
  }

  Future<void> signOut() async {
    await _auth.signOut();
  }
}
