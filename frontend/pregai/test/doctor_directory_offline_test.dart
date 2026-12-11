import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pregai/data/patient_repository.dart';
import 'package:pregai/models/doctor_directory_entry.dart';
import 'package:pregai/screens/doctor_directory_screen.dart';
import 'package:pregai/services/auth_api.dart';
import 'package:pregai/session/user_session.dart';

void main() {
  setUp(() {
    UserSession.currentRole = UserRole.ashaWorker;
    UserSession.currentUserId = 'asha-directory-test';
    UserSession.accessToken = 'test-token';
  });

  tearDown(() {
    AuthApi.clientOverride = null;
    UserSession.currentRole = null;
    UserSession.currentUserId = '';
    UserSession.accessToken = null;
  });

  testWidgets('online eligible directory response is cached locally',
      (tester) async {
    final repository = _DirectoryRepository();
    AuthApi.clientOverride = MockClient((_) async => _response(200, [
          _doctor('doctor-stable-id', 'Eligible Doctor'),
        ]));
    await tester.pumpWidget(MaterialApp(
      home: DoctorDirectoryScreen(
        repository: repository,
        connectivityChanges: const Stream.empty(),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Eligible Doctor'), findsOneWidget);
    expect(repository.cached, hasLength(1));
    expect(repository.cached.single['id'], 'doctor-stable-id');
  });

  testWidgets('cached eligible Doctor can be selected offline with stable ID',
      (tester) async {
    final repository = _DirectoryRepository()
      ..cacheRows = [
        {
          'doctor_id': 'doctor-stable-id',
          'snapshot_json':
              jsonEncode(_doctor('doctor-stable-id', 'Cached Doctor')),
          'cached_at': DateTime.now().toUtc().toIso8601String(),
        },
      ];
    AuthApi.clientOverride = MockClient((_) async =>
        _response(503, <Map<String, dynamic>>[], message: 'Unavailable'));
    final selected = Completer<DoctorDirectoryEntry?>();

    await tester.pumpWidget(MaterialApp(
      home: Builder(
          builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    final result =
                        await Navigator.of(context).push<DoctorDirectoryEntry>(
                      MaterialPageRoute(
                        builder: (_) => DoctorDirectoryScreen(
                          repository: repository,
                          connectivityChanges: const Stream.empty(),
                        ),
                      ),
                    );
                    if (!selected.isCompleted) selected.complete(result);
                  },
                  child: const Text('Open'),
                ),
              )),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Cached Doctor'), findsOneWidget);
    expect(find.text('Select Doctor'), findsOneWidget);
    await tester.tap(find.text('Select Doctor'));
    await tester.pumpAndSettle();

    expect((await selected.future)?.id, 'doctor-stable-id');
  });

  testWidgets('expired directory cache is not selectable offline',
      (tester) async {
    final repository = _DirectoryRepository()
      ..cacheRows = [
        {
          'doctor_id': 'doctor-stable-id',
          'snapshot_json':
              jsonEncode(_doctor('doctor-stable-id', 'Old Doctor')),
          'cached_at': DateTime.now()
              .toUtc()
              .subtract(const Duration(days: 8))
              .toIso8601String(),
        },
      ];
    AuthApi.clientOverride = MockClient((_) async =>
        _response(503, <Map<String, dynamic>>[], message: 'Unavailable'));

    await tester.pumpWidget(MaterialApp(
      home: DoctorDirectoryScreen(
        repository: repository,
        connectivityChanges: const Stream.empty(),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Old Doctor'), findsNothing);
    expect(find.textContaining('cached Doctor directory has expired'),
        findsOneWidget);
    expect(find.text('Select Doctor'), findsNothing);
  });

  testWidgets('authorization failures do not fall back to cached Doctors',
      (tester) async {
    final repository = _DirectoryRepository()
      ..cacheRows = [
        {
          'doctor_id': 'doctor-stable-id',
          'snapshot_json':
              jsonEncode(_doctor('doctor-stable-id', 'Cached Doctor')),
          'cached_at': DateTime.now().toUtc().toIso8601String(),
        },
      ];
    AuthApi.clientOverride = MockClient((_) async =>
        _response(403, <Map<String, dynamic>>[], message: 'Not authorized'));

    await tester.pumpWidget(MaterialApp(
      home: DoctorDirectoryScreen(
        repository: repository,
        connectivityChanges: const Stream.empty(),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Cached Doctor'), findsNothing);
    expect(find.text('Not authorized'), findsOneWidget);
  });
}

Map<String, dynamic> _doctor(String id, String name) => {
      'id': id,
      'full_name': name,
      'specialization': 'Obstetrics',
      'profile_approved': true,
    };

http.Response _response(int status, List<Map<String, dynamic>> doctors,
        {String? message}) =>
    http.Response(
      jsonEncode({
        'status': status >= 200 && status < 300 ? 'success' : 'error',
        'data': doctors,
        if (message != null) 'message': message,
      }),
      status,
      headers: {'content-type': 'application/json'},
    );

class _DirectoryRepository extends PatientRepository {
  List<Map<String, dynamic>> cached = [];
  List<Map<String, Object?>> cacheRows = [];

  @override
  Future<void> saveDoctorDirectoryCache(
      List<Map<String, dynamic>> doctors) async {
    cached = doctors;
    cacheRows = doctors
        .map((doctor) => <String, Object?>{
              'doctor_id': doctor['id'],
              'snapshot_json': jsonEncode(doctor),
              'cached_at': DateTime.now().toUtc().toIso8601String(),
            })
        .toList();
  }

  @override
  Future<List<Map<String, Object?>>> getDoctorDirectoryCache() async =>
      cacheRows;
}
