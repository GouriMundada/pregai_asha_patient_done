import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pregai/data/patient_repository.dart';
import 'package:pregai/screens/patient_records_screen.dart';
import 'package:pregai/services/auth_api.dart';
import 'package:pregai/session/user_session.dart';

void main() {
  tearDown(() {
    AuthApi.clientOverride = null;
    UserSession.currentRole = null;
    UserSession.currentUserId = '';
    UserSession.accessToken = null;
  });

  Future<void> openRecords(WidgetTester tester,
      {required int responseStatus,
      List<Map<String, Object?>>? localRows}) async {
    UserSession.currentRole = UserRole.ashaWorker;
    UserSession.currentUserId = 'asha-1';
    AuthApi.clientOverride = MockClient((_) async => http.Response(
        jsonEncode({'status': 'error', 'message': 'Server unavailable'}),
        responseStatus));
    await tester.pumpWidget(MaterialApp(
      home: PatientRecordsScreen(
        repository: _MemoryPatientRepository(rows: localRows ?? [
          _MemoryPatientRepository._registration,
          {
            ..._MemoryPatientRepository._registration,
            'record_uuid': 'patient-offline-2',
            'name': 'Sonal Mundada',
          },
        ]),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('ASHA sees owner-scoped local patients after server 503',
      (tester) async {
    await openRecords(tester, responseStatus: 503);

    expect(find.text('Rakhi Dagdiya'), findsOneWidget);
    expect(find.text('Sonal Mundada'), findsOneWidget);
    expect(
        find.textContaining(
            'Server unavailable. Showing records saved on this device.'),
        findsOneWidget);
    expect(
        find.text('Unable to verify account access right now.'), findsNothing);

    await tester.enterText(find.byType(TextField), 'Rakhi');
    await tester.pumpAndSettle();
    expect(find.text('Rakhi Dagdiya'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'someone else');
    await tester.pumpAndSettle();
    expect(find.text('No patients match "someone else".'), findsOneWidget);
  });

  testWidgets('ASHA does not use local cache to bypass forbidden access',
      (tester) async {
    await openRecords(tester, responseStatus: 403);

    expect(find.text('Rakhi Dagdiya'), findsNothing);
    expect(find.text('Server unavailable'), findsOneWidget);
  });

  testWidgets(
      'ASHA list merges local patients into a successful server list by ID',
      (tester) async {
    UserSession.currentRole = UserRole.ashaWorker;
    UserSession.currentUserId = 'asha-1';
    AuthApi.clientOverride = MockClient((_) async => http.Response(
          jsonEncode({
            'status': 'success',
            'data': [
              {'id': 'patient-existing', 'name': 'Existing Server Patient'},
              {'id': 'patient-local', 'name': 'Rakhi Dagdiya'},
            ],
          }),
          200,
        ));
    final repository = _MemoryPatientRepository(rows: [
      {
        ..._MemoryPatientRepository._registration,
        'record_uuid': 'patient-local'
      },
      {
        ..._MemoryPatientRepository._registration,
        'record_uuid': 'patient-pending',
        'name': 'New Offline Patient',
        'sync_status': 'pending',
      },
    ]);

    await tester.pumpWidget(
        MaterialApp(home: PatientRecordsScreen(repository: repository)));
    await tester.pumpAndSettle();

    expect(find.text('Rakhi Dagdiya'), findsOneWidget,
        reason: 'A patient returned by both sources is shown only once.');
    expect(find.text('New Offline Patient'), findsOneWidget,
        reason: 'An owner-scoped local patient remains visible online.');
    expect(find.text('Existing Server Patient'), findsOneWidget);
  });

  testWidgets('ASHA sees both local-only patients while backend is online',
      (tester) async {
    UserSession.currentRole = UserRole.ashaWorker;
    UserSession.currentUserId = 'asha-1';
    AuthApi.clientOverride = MockClient((_) async => http.Response(
          jsonEncode({'status': 'success', 'data': <Object>[]}),
          200,
        ));
    final repository = _MemoryPatientRepository(rows: [
      _MemoryPatientRepository._registration,
      {
        ..._MemoryPatientRepository._registration,
        'record_uuid': 'patient-offline-2',
        'name': 'Sonal Mundada',
        'sync_status': 'pending',
      },
      {
        ..._MemoryPatientRepository._registration,
        'record_uuid': 'another-asha-patient',
        'owner_user_id': 'asha-2',
        'name': 'Other ASHA patient',
      },
    ]);

    await tester.pumpWidget(
        MaterialApp(home: PatientRecordsScreen(repository: repository)));
    await tester.pumpAndSettle();

    expect(find.text('Rakhi Dagdiya'), findsOneWidget);
    expect(find.text('Sonal Mundada'), findsOneWidget);
    expect(find.text('Other ASHA patient'), findsNothing,
        reason: 'Local cache access remains scoped to the logged-in ASHA.');
  });

  testWidgets('cached patient opens Patient Details while server returns 503',
      (tester) async {
    await openRecords(tester, responseStatus: 503);

    await tester.tap(find.text('Rakhi Dagdiya'));
    await tester.pumpAndSettle();

    expect(find.text('Patient Details'), findsOneWidget);
    expect(find.text('Rakhi Dagdiya'), findsOneWidget);
  });
}

class _MemoryPatientRepository extends PatientRepository {
  final List<Map<String, Object?>> rows;

  _MemoryPatientRepository({this.rows = const [_registration]});

  static const _registration = <String, Object?>{
    'record_uuid': 'patient-rakhi-1',
    'owner_user_id': 'asha-1',
    'name': 'Rakhi Dagdiya',
    'age': 25,
    'phone': '9999999999',
    'sync_status': 'synced',
  };

  @override
  Future<List<Map<String, Object?>>> getRegistrations(
          {required String ownerUserId}) async =>
      ownerUserId.isEmpty
          ? const []
          : rows
              .where((row) => row['owner_user_id'] == ownerUserId)
              .toList();

  @override
  Future<Map<String, Object?>?> getRegistration(String patientId,
          {required String ownerUserId}) async =>
      patientId == 'patient-rakhi-1' && ownerUserId == 'asha-1'
          ? _registration
          : null;

  @override
  Future<List<Map<String, Object?>>> getPregnancies(String patientId) async =>
      const [];

  @override
  Future<List<Map<String, Object?>>> getAncVisits(String patientId) async =>
      const [];
}
