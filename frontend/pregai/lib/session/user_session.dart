import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/user_role.dart';

export '../models/user_role.dart';

/// Holds the authenticated identity and persists it using platform secure storage.
class UserSession {
  UserSession._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _storageKey = 'pregai_authenticated_session';
  static UserRole? currentRole;
  static String currentUserId = '';
  static String currentUserName = '';
  static String currentUserEmail = '';
  static String? accessToken;
  static String? currentPatientId;

  static bool get isLoggedIn => currentRole != null;
  static bool get isAshaWorker => currentRole == UserRole.ashaWorker;
  static bool get isDoctor => currentRole == UserRole.doctor;
  static bool get isPatient => currentRole == UserRole.patient;
  static bool get isAdmin => currentRole == UserRole.admin;
  static bool get canRecordAnc => isAshaWorker || isDoctor;

  /// A safe account label for UI display. Internal IDs are never used here.
  static String get displayName {
    final name = currentUserName.trim();
    final isInternalId = name == currentUserId.trim() ||
        RegExp(
          r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
        ).hasMatch(name) ||
        RegExp(r'^\d+$').hasMatch(name);
    if (name.isNotEmpty && !isInternalId) return name;
    return currentUserEmail.trim();
  }

  static String _roleValue(UserRole role) => switch (role) {
        UserRole.patient => 'patient',
        UserRole.doctor => 'doctor',
        UserRole.ashaWorker => 'asha_worker',
        UserRole.admin => 'admin',
      };

  static UserRole? _roleFromValue(String value) => switch (value) {
        'patient' => UserRole.patient,
        'doctor' => UserRole.doctor,
        'asha_worker' => UserRole.ashaWorker,
        'admin' => UserRole.admin,
        _ => null,
      };

  static Future<void> persist() async {
    final role = currentRole;
    final token = accessToken;
    if (role == null || token == null || token.isEmpty) {
      throw StateError('There is no authenticated session to persist.');
    }
    await _storage.write(
        key: _storageKey,
        value: jsonEncode({
          'role': _roleValue(role),
          'user_id': currentUserId,
          'full_name': currentUserName,
          'email': currentUserEmail,
          'patient_id': currentPatientId,
          'access_token': token,
        }));
  }

  static Future<void> updateProfileCache({required String name}) async {
    currentUserName = name.trim();
    await persist();
  }

  static Future<void> restore() async {
    try {
      final raw = await _storage.read(key: _storageKey);
      if (raw == null) return;
      final value = jsonDecode(raw);
      if (value is! Map<String, dynamic>) {
        throw const FormatException('Invalid session data.');
      }
      final role = _roleFromValue(value['role']?.toString() ?? '');
      final token = value['access_token']?.toString();
      if (role == null || token == null || !_isUnexpired(token)) {
        throw const FormatException('Expired session.');
      }
      currentRole = role;
      currentUserId = value['user_id']?.toString() ?? '';
      currentUserName = value['full_name']?.toString() ?? '';
      currentUserEmail = value['email']?.toString() ?? '';
      currentPatientId = value['patient_id']?.toString();
      accessToken = token;
    } catch (_) {
      _clearMemory();
      try {
        await _storage.delete(key: _storageKey);
      } catch (_) {
        // If platform storage itself is unavailable, continue as signed out.
      }
    }
  }

  static bool _isUnexpired(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return false;
      final claims = jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      final expiry = claims is Map ? claims['exp'] : null;
      return expiry is num &&
          expiry > DateTime.now().toUtc().millisecondsSinceEpoch / 1000;
    } catch (_) {
      return false;
    }
  }

  static void _clearMemory() {
    currentRole = null;
    currentUserId = '';
    currentUserName = '';
    currentUserEmail = '';
    currentPatientId = null;
    accessToken = null;
  }

  static void logout() {
    _clearMemory();
    unawaited(_storage.delete(key: _storageKey).catchError((_) {}));
  }
}
