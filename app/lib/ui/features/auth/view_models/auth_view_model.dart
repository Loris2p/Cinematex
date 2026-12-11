import 'package:cinematex_core/cinematex_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../data/repositories/auth_repository.dart';

/// Authentication state for the Firebase Client/Family account.
enum AuthStatus { unauthenticated, authenticated }

/// ViewModel managing Firebase Client/Family authentication lifecycle.
class AuthViewModel extends AsyncNotifier<AuthStatus> {
  @override
  Future<AuthStatus> build() async {
    final repo = ref.watch(authRepositoryProvider);
    try {
      final session = await repo.restoreSession();
      return session != null
          ? AuthStatus.authenticated
          : AuthStatus.unauthenticated;
    } on AuthException {
      return AuthStatus.unauthenticated;
    } on NetworkException {
      return AuthStatus.unauthenticated;
    } on StorageException {
      return AuthStatus.unauthenticated;
    }
  }

  /// Signs in with Firebase Email/Password and updates auth state.
  ///
  /// Rethrows [CinematexException] so the Login view can display a localized error.
  Future<void> signIn({required String email, required String password}) async {
    final repo = ref.read(authRepositoryProvider);
    await repo.signIn(email: email, password: password);
    state = const AsyncData(AuthStatus.authenticated);
  }

  /// Signs out and returns to [AuthStatus.unauthenticated].
  Future<void> signOut() async {
    final repo = ref.read(authRepositoryProvider);
    await repo.signOut();
    state = const AsyncData(AuthStatus.unauthenticated);
  }
}

final authViewModelProvider = AsyncNotifierProvider<AuthViewModel, AuthStatus>(
  AuthViewModel.new,
);
