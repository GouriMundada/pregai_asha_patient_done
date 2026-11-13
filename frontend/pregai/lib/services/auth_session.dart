import '../session/user_session.dart';

/// Reads the server-authenticated role held by the app session.
class AuthSession {
  AuthSession._();

  static bool get isLoggedIn => UserSession.isLoggedIn;
  static UserRole? get currentRole => UserSession.currentRole;
  static void logout() => UserSession.logout();
  static bool hasRole(Set<UserRole> allowedRoles) {
    final role = UserSession.currentRole;
    return role != null && allowedRoles.contains(role);
  }
}
