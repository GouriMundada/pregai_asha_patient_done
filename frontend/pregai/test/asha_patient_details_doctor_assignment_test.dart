import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pregai/data/patient_repository.dart';
import 'package:pregai/screens/patient_details_screen.dart';
import 'package:pregai/services/auth_api.dart';
import 'package:pregai/session/user_session.dart';

void main() {
  setUp(() {
    UserSession.currentRole = UserRole.ashaWorker;
    UserSession.currentUserId = 'asha-1';
    UserSession.accessToken = 'test-token';
  });

  tearDown(() {
    AuthApi.clientOverride = null;
    UserSession.currentRole = null;
    UserSession.currentUserId = '';
    UserSession.accessToken = null;
  });

  testWidgets(
      'ASHA assigns a directory Doctor by user ID and refreshes details',
      (tester) async {
    final repository = _AssignmentRepository();
    var patientFetches = 0;
    var assignmentBody = <String, dynamic>{};
    AuthApi.clientOverride = MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/api/patients/patient-1') {
        patientFetches++;
        return _json({
          'status': 'success',
          'data': {
            'patient': {
              'id': 'patient-1',
              'name': 'Test Patient',
              'age': 27,
              'phone': '9999999999',
              'address': 'Village',
              'preferred_language': 'Hindi',
              'pregnancies': [],
              'anc_visits': [],
              'risk_assessments': [],
              if (patientFetches > 1) 'assigned_doctor_id': 'doctor-yati-id',
            },
          },
        });
      }
      if (request.method == 'GET' &&
          request.url.path == '/api/doctors/directory') {
        final doctors = [
          {
            'id': 'doctor-yati-id',
            'full_name': 'Yati',
            'specialization': 'Obstetrics',
            'email': 'yati@example.com',
          },
          {
            'id': 'doctor-priti-id',
            'full_name': 'Priti',
            'specialization': null,
            'email': 'priti@example.com',
          },
        ];
        final name = request.url.queryParameters['name']?.toLowerCase() ?? '';
        return _json({
          'status': 'success',
          'data': doctors
              .where((doctor) =>
                  doctor['full_name'].toString().toLowerCase().contains(name))
              .toList(),
        });
      }
      if (request.method == 'GET' &&
          request.url.path == '/api/doctors/directory/doctor-yati-id') {
        return _json({
          'status': 'success',
          'data': {
            'profile': {
              'id': 'doctor-yati-id',
              'full_name': 'Yati',
              'specialization': 'Obstetrics',
              'qualification': 'MBBS',
              'profile_approved': true,
            },
          },
        });
      }
      if (request.method == 'PUT' &&
          request.url.path == '/api/patients/patient-1') {
        assignmentBody = jsonDecode(request.body) as Map<String, dynamic>;
        return _json({
          'status': 'success',
          'data': {
            'patient': {
              'id': 'patient-1',
              'assigned_doctor_id': 'doctor-yati-id',
            },
          },
        });
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: PatientDetailsScreen(
        patientId: 'patient-1',
        repository: repository,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Assign or Reassign Doctor'));
    await tester.tap(find.text('Assign or Reassign Doctor'));
    await tester.pumpAndSettle();

    expect(find.text('Yati'), findsOneWidget);
    expect(find.text('Obstetrics'), findsOneWidget);
    expect(find.text('Priti'), findsOneWidget);
    expect(find.textContaining('@example.com'), findsNothing);

    await tester.tap(find.text('Search and filters'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Doctor name'), 'Yat');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(find.text('Yati'), findsOneWidget);
    expect(find.text('Priti'), findsNothing);
    await tester.tap(find.text('Search and filters'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('View Profile'));
    await tester.tap(find.text('View Profile'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Select This Doctor'));
    await tester.tap(find.text('Select This Doctor'));
    await tester.pumpAndSettle();

    expect(assignmentBody, {'assigned_doctor_id': 'doctor-yati-id'});
    expect(repository.lastValues, {
      'assigned_doctor_id': 'doctor-yati-id',
      'assigned_doctor_email': '',
    });
    expect(repository.lastQueueSync, isFalse);
    expect(patientFetches, greaterThanOrEqualTo(2));
  });

  testWidgets('directory error can retry and empty results are explained',
      (tester) async {
    var directoryRequests = 0;
    AuthApi.clientOverride = MockClient((request) async {
      if (request.url.path == '/api/patients/patient-1') {
        return _json({
          'status': 'success',
          'data': {
            'patient': {
              'id': 'patient-1',
              'name': 'Test Patient',
              'age': 27,
              'phone': '9999999999',
              'address': 'Village',
              'preferred_language': 'Hindi',
              'pregnancies': [],
              'anc_visits': [],
              'risk_assessments': [],
            },
          },
        });
      }
      if (request.url.path == '/api/doctors/directory') {
        directoryRequests++;
        if (directoryRequests == 1) {
          return _json({'status': 'error', 'message': 'Unavailable'}, 503);
        }
        return _json({'status': 'success', 'data': []});
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: PatientDetailsScreen(
        patientId: 'patient-1',
        repository: _AssignmentRepository(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Assign or Reassign Doctor'));
    await tester.tap(find.text('Assign or Reassign Doctor'));
    await tester.pumpAndSettle();
    expect(find.text('Doctor Directory'), findsOneWidget);
    expect(find.text('Doctor Directory'), findsOneWidget);

    expect(find.textContaining('No cached Doctor directory is available'),
        findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No approved Doctor profiles match these filters.'),
        findsOneWidget);
    expect(directoryRequests, 2);
  });

  testWidgets('directory displays a loading state while Doctors are fetched',
      (tester) async {
    final directoryResponse = Completer<http.Response>();
    AuthApi.clientOverride = MockClient((request) async {
      if (request.url.path == '/api/patients/patient-1') {
        return _json({
          'status': 'success',
          'data': {
            'patient': {
              'id': 'patient-1',
              'name': 'Test Patient',
              'age': 27,
              'phone': '9999999999',
              'address': 'Village',
              'preferred_language': 'Hindi',
              'pregnancies': [],
              'anc_visits': [],
              'risk_assessments': [],
            },
          },
        });
      }
      if (request.url.path == '/api/doctors/directory') {
        return directoryResponse.future;
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: PatientDetailsScreen(
        patientId: 'patient-1',
        repository: _AssignmentRepository(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Assign or Reassign Doctor'));
    await tester.tap(find.text('Assign or Reassign Doctor'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Doctor Directory'), findsOneWidget);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    directoryResponse.complete(_json({
      'status': 'success',
      'data': [
        {'id': 'doctor-yati-id', 'full_name': 'Yati', 'specialization': null},
      ],
    }));
    await tester.pumpAndSettle();
    expect(find.text('Yati'), findsOneWidget);
  });
}

http.Response _json(Map<String, dynamic> value, [int statusCode = 200]) =>
    http.Response(
      jsonEncode(value),
      statusCode,
      headers: {'content-type': 'application/json'},
    );

class _AssignmentRepository extends PatientRepository {
  Map<String, Object?>? lastValues;
  bool? lastQueueSync;

  @override
  Future<Map<String, Object?>?> getRegistration(String patientId,
          {required String ownerUserId}) async =>
      null;

  @override
  Future<List<Map<String, Object?>>> getPregnancies(String patientId) async =>
      const [];

  @override
  Future<List<Map<String, Object?>>> getAncVisits(String patientId) async =>
      const [];

  @override
  Future<bool> updateRegistration({
    required String patientId,
    required String ownerUserId,
    required Map<String, Object?> values,
    bool queueSync = true,
  }) async {
    lastValues = values;
    lastQueueSync = queueSync;
    return true;
  }
}
