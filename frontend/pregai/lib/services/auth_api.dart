import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import '../models/doctor_directory_entry.dart';
import '../session/user_session.dart';

class AuthApiException implements Exception {
  final String message;
  final int? statusCode;
  final int? retryAfterSeconds;
  final String? responseBody;
  const AuthApiException(this.message,
      {this.statusCode, this.retryAfterSeconds, this.responseBody});
  @override
  String toString() => message;
}

class AuthApi {
  AuthApi._();
  static const _configuredBaseUrl =
      String.fromEnvironment('PREG_API_BASE_URL', defaultValue: '');
  static String get baseUrl {
    final configured = _configuredBaseUrl.trim();
    if (configured.isNotEmpty) return configured;
    // Keep local Flutter Web development usable when the IDE launch config
    // omits --dart-define. Release builds still require an explicit API URL.
    if (!kReleaseMode && kIsWeb) return 'http://127.0.0.1:5000/api';
    return '';
  }
  static final http.Client _defaultClient = http.Client();
  static http.Client? _clientOverride;

  static Uri _uri(String path) {
    if (baseUrl.isEmpty && _clientOverride == null) {
      throw const AuthApiException(
          'The API address is not configured for this build.');
    }
    final requestBase = baseUrl.isEmpty ? 'http://test.invalid/api' : baseUrl;
    return Uri.parse('$requestBase$path');
  }

  static set clientOverride(http.Client? client) => _clientOverride = client;

  static Future<Map<String, dynamic>> _post(
      String path, Map<String, dynamic> body) async {
    try {
      final response = await (_clientOverride ?? _defaultClient)
          .post(_uri(path), headers: _headers(), body: jsonEncode(body))
          .timeout(const Duration(seconds: 20));
      return _parse(response);
    } on AuthApiException {
      rethrow;
    } on Exception {
      throw const AuthApiException(
          'Unable to reach the authentication server. Check your connection and try again.');
    }
  }

  static Map<String, String> _headers() => {
        'Content-Type': 'application/json',
        if (UserSession.accessToken != null)
          'Authorization': 'Bearer ${UserSession.accessToken}',
      };

  static Map<String, dynamic> _parse(http.Response response) {
    try {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        if (response.statusCode == 401 && UserSession.accessToken != null) {
          UserSession.logout();
        }
        final responseData = data['data'];
        final retryAfter =
            responseData is Map ? responseData['retry_after_seconds'] : null;
        throw AuthApiException(
          data['message']?.toString() ?? 'Request failed.',
          statusCode: response.statusCode,
          retryAfterSeconds: retryAfter is num ? retryAfter.toInt() : null,
          responseBody: response.body,
        );
      }
      final body = data['data'];
      if (body is List) return {'items': body};
      if (body is Map) return Map<String, dynamic>.from(body);
      return {'value': body};
    } on AuthApiException {
      rethrow;
    } on Exception {
      throw AuthApiException(
        'The server returned an invalid response. Please try again later.',
        statusCode: response.statusCode,
        responseBody: response.body,
      );
    }
  }

  static Future<Map<String, dynamic>> _put(
      String path, Map<String, dynamic> body) async {
    try {
      final response = await (_clientOverride ?? _defaultClient)
          .put(_uri(path), headers: _headers(), body: jsonEncode(body))
          .timeout(const Duration(seconds: 20));
      return _parse(response);
    } on AuthApiException {
      rethrow;
    } on Exception {
      throw const AuthApiException(
          'Unable to reach the server. Check your connection and try again.');
    }
  }

  static Future<Map<String, dynamic>?> getMyPatient() async {
    try {
      final response = await (_clientOverride ?? _defaultClient)
          .get(_uri('/patients/me'), headers: _headers())
          .timeout(const Duration(seconds: 20));
      final data = _parse(response);
      if (data.containsKey('patient') && data['patient'] == null) return null;
      final patient = data['patient'] ?? data;
      return patient is Map ? Map<String, dynamic>.from(patient) : null;
    } on AuthApiException {
      rethrow;
    } on Exception {
      throw const AuthApiException(
          'Unable to load your health record. Check your connection and try again.');
    }
  }

  static Future<bool> serverHealthy() async {
    if (baseUrl.isEmpty && _clientOverride == null) {
      debugPrint(
          '[sync-status] PREG_API_BASE_URL is not configured in this build');
      return false;
    }
    try {
      final response = await (_clientOverride ?? _defaultClient)
          .get(_uri('/health'), headers: _headers())
          .timeout(const Duration(seconds: 8));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        debugPrint('[sync-status] configured backend health returned '
            'HTTP ${response.statusCode}');
        return false;
      }
      final decoded = jsonDecode(response.body);
      final data = decoded is Map ? decoded['data'] : null;
      final databaseAvailable =
          data is Map && data['database_available'] == true;
      if (!databaseAvailable) {
        debugPrint('[sync-status] configured backend health reports '
            'database unavailable');
      }
      return databaseAvailable;
    } on Exception catch (error) {
      debugPrint('[sync-status] configured backend health check failed: '
          '${error.runtimeType}');
      return false;
    }
  }

  static Future<Map<String, dynamic>> _get(String path) async {
    try {
      final response = await (_clientOverride ?? _defaultClient)
          .get(_uri(path), headers: _headers())
          .timeout(const Duration(seconds: 20));
      return _parse(response);
    } on AuthApiException {
      rethrow;
    } on Exception {
      throw const AuthApiException(
          'Unable to reach the server. Check your connection and try again.');
    }
  }

  static Future<List<Map<String, dynamic>>> getPatients() async {
    final data = await _get('/patients');
    final items = data['items'];
    if (items is! List) {
      throw const AuthApiException(
          'The server returned an invalid patient records response. Please try again later.');
    }
    return items
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  static Future<List<Map<String, dynamic>>>
      getPendingPatientAssignmentRequests() async {
    final data = await _get('/patient-assignment-requests');
    final items = data['items'];
    if (items is! List) {
      throw const AuthApiException(
          'The server returned an invalid assignment requests response. Please try again later.');
    }
    return items
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  static Future<void> respondToPatientAssignmentRequest(String assignmentId,
      {required bool accept}) async {
    final action = accept ? 'accept' : 'reject';
    await _post('/patient-assignments/$assignmentId/$action', const {});
  }

  static Future<List<DoctorDirectoryEntry>> getDoctorDirectory(
      {Map<String, String> filters = const {}}) async {
    final query = filters.entries
        .where((entry) => entry.value.trim().isNotEmpty)
        .map((entry) => MapEntry(entry.key, entry.value.trim()));
    final suffix = query.isEmpty
        ? ''
        : '?${Uri(queryParameters: Map.fromEntries(query)).query}';
    final data = await _get('/doctors/directory$suffix');
    final items = data['items'];
    if (items is! List) {
      throw const AuthApiException(
          'The server returned an invalid Doctor directory response. Please try again later.');
    }
    return items
        .whereType<Map>()
        .map((item) =>
            DoctorDirectoryEntry.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  static Future<Map<String, dynamic>> getPatient(String id) async {
    final data = await _get('/patients/$id');
    final patient = data['patient'] ?? data;
    return Map<String, dynamic>.from(patient as Map);
  }

  static Future<Map<String, dynamic>> updatePatient(
      String id, Map<String, dynamic> values) async {
    final data = await _put('/patients/$id', values);
    final patient = data['patient'] ?? data;
    return Map<String, dynamic>.from(patient as Map);
  }

  static Future<Map<String, dynamic>> getMyProfile() async {
    final data = await _get('/auth/me');
    return Map<String, dynamic>.from(data['user'] as Map);
  }

  static Future<Map<String, dynamic>> getMyDoctorProfile() async {
    final data = await _get('/doctors/me/profile');
    return Map<String, dynamic>.from(data['profile'] as Map);
  }

  static Future<Map<String, dynamic>> updateMyDoctorProfile(
      Map<String, dynamic> values) async {
    final data = await _put('/doctors/me/profile', values);
    return Map<String, dynamic>.from(data['profile'] as Map);
  }

  static Future<Map<String, dynamic>> doctorProfile(String id) async {
    final data = await _get('/doctors/directory/${Uri.encodeComponent(id)}');
    return Map<String, dynamic>.from(data['profile'] as Map);
  }

  static Future<void> uploadDoctorPhoto({
    required List<int> bytes,
    required String fileName,
    required String contentType,
  }) async {
    try {
      final request = http.MultipartRequest('POST', _uri('/doctors/me/photo'))
        ..headers.addAll({
          if (UserSession.accessToken != null)
            'Authorization': 'Bearer ${UserSession.accessToken}',
        });
      request.files.add(http.MultipartFile.fromBytes('file', bytes,
          filename: fileName, contentType: MediaType.parse(contentType)));
      final response = await (_clientOverride ?? _defaultClient)
          .send(request)
          .timeout(const Duration(seconds: 60));
      _parse(await http.Response.fromStream(response));
    } on AuthApiException {
      rethrow;
    } on Exception {
      throw const AuthApiException(
          'Private profile photo storage is unavailable.');
    }
  }

  static Future<Map<String, dynamic>> reviewProfessionalDoctor(
      String id, String action, String reason) async {
    final data = await _post(
        '/admin/doctors/${Uri.encodeComponent(id)}/verification',
        {'action': action, 'reason': reason});
    return Map<String, dynamic>.from(data['doctor'] as Map);
  }

  static Future<List<Map<String, dynamic>>> getDoctorVerificationHistory(
      String id) async {
    final data = await _get(
        '/admin/doctors/${Uri.encodeComponent(id)}/verification-history');
    return (data['items'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  static Future<Map<String, dynamic>> updateMyProfile(
      {required String fullName, String? phone}) async {
    final data = await _put('/auth/me', {
      'full_name': fullName.trim(),
      if (phone != null) 'phone': phone.trim(),
    });
    return Map<String, dynamic>.from(data['user'] as Map);
  }

  static Future<Map<String, dynamic>> assessRisk(String patientId) =>
      _post('/risk-assessment', {'patient_id': patientId});

  static Future<Map<String, dynamic>?> getNutritionPreference(
      String patientId) async {
    final data = await _get('/patients/$patientId/nutrition-preferences');
    final value = data['value'] ?? data['preference'];
    return value is Map ? Map<String, dynamic>.from(value) : null;
  }

  static Future<Map<String, dynamic>> syncRecord(
      {required String type,
      required String id,
      required Map<String, dynamic> payload}) async {
    final path = switch (type) {
      'patient' => '/patients/$id',
      'pregnancy' => '/pregnancies/$id',
      'anc_visit' => '/anc-visits/$id',
      'nutrition_preference' => '/patients/$id/nutrition-preferences',
      _ => throw const AuthApiException('Unsupported local record type.'),
    };
    return _put(path, payload);
  }

  static Future<int> sendOtp(String email, UserRole role) async {
    final roleValue = _roleName(role);
    debugPrint('[registration] selected_role=$roleValue');
    final data = await _post('/auth/otp', {'email': email, 'role': roleValue});
    final cooldown = data['resend_after_seconds'];
    return cooldown is num ? cooldown.toInt() : 60;
  }

  static Future<void> register(
      {required String name,
      required String email,
      required String password,
      required String otp,
      required UserRole role}) async {
    final roleValue = _roleName(role);
    debugPrint('[registration] submitted_role=$roleValue');
    await _post('/auth/register', {
      'full_name': name,
      'email': email,
      'password': password,
      'otp': otp,
      'role': roleValue
    });
  }

  static Future<void> requestPasswordReset(String email) async {
    await _post('/auth/password-reset/request', {'email': email.trim()});
  }

  static Future<void> confirmPasswordReset(
      {required String token,
      required String newPassword,
      required String confirmPassword}) async {
    await _post('/auth/password-reset/confirm', {
      'token': token.trim(),
      'new_password': newPassword,
      'confirm_password': confirmPassword,
    });
  }

  static Future<
          ({
            String id,
            String name,
            String email,
            String? patientId,
            UserRole role,
            String token
          })>
      login(
          {required String email,
          required String password,
          required UserRole selectedRole}) async {
    final data = await _post('/auth/login', {
      'email': email,
      'password': password,
      'role': _roleName(selectedRole)
    });
    final user = Map<String, dynamic>.from(data['user'] as Map);
    return (
      id: user['id'].toString(),
      name: user['full_name'].toString(),
      email: user['email'].toString(),
      patientId: user['patient_id']?.toString(),
      role: _parseRole(user['role'].toString()),
      token: data['access_token'].toString()
    );
  }

  static String _roleName(UserRole role) => switch (role) {
        UserRole.patient => 'patient',
        UserRole.doctor => 'doctor',
        UserRole.ashaWorker => 'asha_worker',
        UserRole.admin => 'admin',
      };
  static UserRole _parseRole(String role) => switch (role) {
        'patient' => UserRole.patient,
        'doctor' => UserRole.doctor,
        'asha_worker' => UserRole.ashaWorker,
        'admin' => UserRole.admin,
        _ => throw const AuthApiException(
            'The server returned an unsupported account role.')
      };

  static Future<List<Map<String, dynamic>>> getAdminDoctors(
      {String? status}) async {
    final query =
        status == null ? '' : '?status=${Uri.encodeQueryComponent(status)}';
    final data = await _get('/admin/doctors$query');
    final items = data['items'];
    if (items is! List) {
      throw const AuthApiException(
          'The server returned an invalid Doctor list.');
    }
    return items
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  static Future<Map<String, dynamic>> getAdminDoctor(String id) async {
    final data = await _get('/admin/doctors/${Uri.encodeComponent(id)}');
    return Map<String, dynamic>.from(data['doctor'] as Map);
  }

  static Future<Map<String, dynamic>> createAdminDoctor(
      Map<String, dynamic> values) async {
    final data = await _post('/admin/doctors', values);
    return Map<String, dynamic>.from(data['doctor'] as Map);
  }

  static Future<Map<String, dynamic>> updateAdminDoctor(
      String id, Map<String, dynamic> values) async {
    final data =
        await _put('/admin/doctors/${Uri.encodeComponent(id)}', values);
    return Map<String, dynamic>.from(data['doctor'] as Map);
  }

  static Future<Map<String, dynamic>> reviewAdminDoctor(String id,
      {required bool approve}) async {
    final path =
        '/admin/doctors/${Uri.encodeComponent(id)}/${approve ? 'approve' : 'reject'}';
    final data = await _post(path, const {});
    return Map<String, dynamic>.from(data['doctor'] as Map);
  }

  static Future<Map<String, dynamic>> setAdminDoctorActive(
      String id, bool active) async {
    final data = await _put('/admin/doctors/${Uri.encodeComponent(id)}/status',
        {'is_active': active});
    return Map<String, dynamic>.from(data['doctor'] as Map);
  }
}
