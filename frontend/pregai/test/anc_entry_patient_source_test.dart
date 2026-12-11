import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pregai/data/patient_repository.dart';
import 'package:pregai/screens/anc_entry_screen.dart';
import 'package:pregai/screens/home_screen.dart';
import 'package:pregai/services/auth_api.dart';
import 'package:pregai/session/user_session.dart';

const _patient = <String, dynamic>{
  'id': 'patient-sonal-1',
  'name': 'Sonal Mundada',
  'age': 28,
  'phone': '9876543210',
  'address': 'Village',
  'preferred_language': 'Hindi',
  'email': 'sonal@example.test',
};

const _pregnancy = <String, dynamic>{
  'id': 'pregnancy-sonal-1',
  'patient_id': 'patient-sonal-1',
  'lmp': '2026-03-01',
  'edd': '2026-12-06',
  'gestational_age_weeks': 24,
  'gravidity': 2,
  'parity': 1,
  'pregnancy_type': 'singleton',
  'previous_preeclampsia': false,
  'previous_gestational_diabetes': false,
  'previous_c_section': false,
};

void main() {
  tearDown(() {
    AuthApi.clientOverride = null;
    UserSession.currentRole = null;
    UserSession.accessToken = null;
    UserSession.currentUserId = '';
  });

  Future<void> openAnc(WidgetTester tester,
      {bool withPregnancy = true,
      String? patientId,
      PatientRepository? repository,
      bool serverAvailable = true,
      UserRole role = UserRole.ashaWorker}) async {
    UserSession.currentRole = role;
    AuthApi.clientOverride = MockClient((request) async {
      if (!serverAvailable) {
        return http.Response(
            jsonEncode({'status': 'error', 'message': 'Unavailable'}), 503);
      }
      final data = request.url.path == '/api/patients'
          ? <String, dynamic>{
              'data': [_patient]
            }
          : <String, dynamic>{
              'data': {
                ..._patient,
                'pregnancies': withPregnancy ? [_pregnancy] : <dynamic>[],
                'anc_visits': <dynamic>[],
              },
            };
      return http.Response(jsonEncode(data), 200,
          headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(MaterialApp(
      home: AncEntryScreen(
        patientId: patientId,
        patientName: patientId == null ? null : 'Sonal Mundada',
        pregnancyId: patientId == null ? null : 'pregnancy-sonal-1',
        repository: repository,
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('server patient and pregnancy load by actual IDs',
      (tester) async {
    await openAnc(tester);

    expect(find.text('Sonal Mundada'), findsWidgets);
    expect(find.textContaining('2026-03-01'), findsOneWidget);
    expect(
      find.byWidgetPredicate((widget) =>
          widget is TextFormField && widget.controller?.text == '24'),
      findsOneWidget,
    );
  });

  testWidgets('Patient cannot see the ANC entry action on Home',
      (tester) async {
    UserSession.currentRole = UserRole.patient;
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));

    expect(find.text('ANC Entry'), findsNothing);
  });

  testWidgets('Patient cannot open ANC entry or load its form', (tester) async {
    UserSession.currentRole = UserRole.patient;
    await tester.pumpWidget(const MaterialApp(home: AncEntryScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Only authorized health workers can record ANC visits.'),
        findsOneWidget);
    expect(find.text('Save ANC Data'), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
  });

  testWidgets('Doctor can open ANC entry for assigned-patient workflow',
      (tester) async {
    await openAnc(tester, role: UserRole.doctor);

    expect(find.text('ANC Entry'), findsOneWidget);
    expect(find.text('Sonal Mundada'), findsWidgets);
    expect(find.text('Save ANC Data'), findsOneWidget);
  });

  testWidgets('patient passed from Patient Details stays preselected',
      (tester) async {
    await openAnc(tester, patientId: 'patient-sonal-1');

    expect(find.text('Sonal Mundada'), findsWidgets);
    expect(find.text('Pregnancy information loaded'), findsOneWidget);
    expect(find.textContaining('2026-03-01'), findsOneWidget);
  });

  testWidgets('local patient and pregnancy stay available while offline',
      (tester) async {
    final repository = _MemoryPatientRepository(
      registrations: [
        {
          'record_uuid': 'patient-sonal-1',
          'name': 'Sonal Mundada',
          'email': 'sonal@example.test',
          'sync_status': 'synced',
        },
      ],
      pregnancies: [_pregnancy],
    );
    await openAnc(tester, repository: repository, serverAvailable: false);

    expect(find.text('Sonal Mundada'), findsWidgets);
    expect(find.text('Pregnancy information loaded'), findsOneWidget);
    expect(find.textContaining('2026-03-01'), findsOneWidget);
  });

  testWidgets('locally pending patient is selectable in ANC Entry offline',
      (tester) async {
    final repository = _MemoryPatientRepository(
      registrations: [
        {
          'record_uuid': 'patient-sonal-1',
          'name': 'Sonal Mundada',
          'sync_status': 'pending',
        },
      ],
      pregnancies: [_pregnancy],
    );
    await openAnc(tester, repository: repository, serverAvailable: false);

    expect(find.text('Sonal Mundada'), findsWidgets);
    expect(find.text('Pregnancy information loaded'), findsOneWidget);
    expect(find.textContaining('2026-03-01'), findsOneWidget);
  });

  testWidgets('patient dropdown requires intent and search focus',
      (tester) async {
    await openAnc(tester);
    final searchField = find.descendant(
      of: find.byType(TapRegion),
      matching: find.byType(TextField),
    );
    final dropdown = find.byKey(const ValueKey('anc-patient-dropdown'));
    final searchFocusNode = tester.widget<TextField>(searchField).focusNode!;

    expect(searchField, findsOneWidget);
    expect(searchFocusNode.hasFocus, isFalse);
    expect(dropdown, findsNothing);
    expect(find.byIcon(Icons.person_outline_rounded), findsNothing);

    searchFocusNode.requestFocus();
    await tester.pumpAndSettle();
    expect(searchFocusNode.hasFocus, isTrue);
    expect(dropdown, findsNothing);
    searchFocusNode.unfocus();
    await tester.pumpAndSettle();

    await tester.ensureVisible(searchField);
    await tester.tap(searchField);
    await tester.pumpAndSettle();
    expect(dropdown, findsOneWidget);
    expect(find.byIcon(Icons.person_outline_rounded), findsOneWidget);

    await tester.enterText(searchField, 'no matching patient');
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.person_outline_rounded), findsNothing);

    await tester.enterText(searchField, 'Sonal');
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.person_outline_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.person_outline_rounded));
    await tester.pumpAndSettle();
    expect(dropdown, findsNothing);
    expect(find.byIcon(Icons.person_outline_rounded), findsNothing);
    expect(find.text('Selected Patient'), findsOneWidget);
    expect(find.text('Pregnancy information loaded'), findsOneWidget);

    await tester.tap(searchField);
    await tester.pumpAndSettle();
    expect(dropdown, findsOneWidget);

    await tester.tap(find.text('ANC Entry'));
    await tester.pumpAndSettle();
    expect(dropdown, findsNothing);
    expect(find.byIcon(Icons.person_outline_rounded), findsNothing);

    await tester.ensureVisible(searchField);
    await tester.tap(searchField);
    await tester.pumpAndSettle();
    expect(dropdown, findsOneWidget);
    expect(find.byIcon(Icons.person_outline_rounded), findsOneWidget);

    final visitDateField = find.byType(TextFormField).first;
    await tester.ensureVisible(visitDateField);
    await tester.tap(visitDateField);
    await tester.pumpAndSettle();
    expect(dropdown, findsNothing);
    expect(find.byType(DatePickerDialog), findsOneWidget);
    Navigator.of(tester.element(find.byType(DatePickerDialog))).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('missing pregnancy offers the existing pregnancy form',
      (tester) async {
    await openAnc(tester, withPregnancy: false);

    expect(find.text('No saved pregnancy information exists for this patient.'),
        findsOneWidget);
    await tester.tap(find.text('Add Pregnancy Information'));
    await tester.pumpAndSettle();
    expect(find.text('Add Pregnancy Information'), findsOneWidget);
    expect(find.text('Last Menstrual Period (LMP)'), findsOneWidget);
  });

  testWidgets('ANC save keeps the selected patient and pregnancy IDs',
      (tester) async {
    final repository = _MemoryPatientRepository();
    UserSession.currentRole = UserRole.ashaWorker;
    await openAnc(tester, repository: repository);

    final fields =
        tester.widgetList<TextFormField>(find.byType(TextFormField)).toList();
    fields[3].controller?.text = '130'; // Systolic BP
    fields[4].controller?.text = '85'; // Diastolic BP
    fields[5].controller?.text = '82'; // Maternal heart rate
    fields[6].controller?.text = '140'; // Fetal heart rate
    fields[7].controller?.text = '60'; // Weight
    fields[8].controller?.text = '36.8'; // Temperature
    fields[9].controller?.text = '10.5'; // Hemoglobin
    fields[10].controller?.text = '88'; // Blood glucose
    await tester.ensureVisible(find.text('Save ANC Data'));
    await tester.tap(find.text('Save ANC Data'));
    await tester.pumpAndSettle();

    expect(repository.savedVisit?['patient_id'], 'patient-sonal-1');
    expect(repository.savedVisit?['pregnancy_id'], 'pregnancy-sonal-1');
    expect(repository.savedVisit?['systolic_bp'], 130);
    expect(repository.savedVisit?['diastolic_bp'], 85);
    expect(repository.savedVisit?['maternal_heart_rate'], 82);
    expect(repository.savedVisit?['fetal_heart_rate'], 140);
    expect(repository.savedVisit?['weight'], 60.0);
    expect(repository.savedVisit?['temperature'], 36.8);
    expect(repository.savedVisit?['hemoglobin'], 10.5);
    expect(repository.savedVisit?['blood_glucose'], 88.0);
    expect(repository.savedVisit?['urine_protein'], 'Negative');
    expect(repository.savedVisit?['blood_glucose_type'], 'fasting');
    expect(repository.savedVisit?['symptoms'], '[]');
    expect(repository.savedVisit?['decreased_fetal_movement'], false);
  });

  testWidgets('ANC visit is accepted locally when the server is offline',
      (tester) async {
    final repository = _MemoryPatientRepository(
      registrations: [
        {
          'record_uuid': 'patient-sonal-1',
          'name': 'Sonal Mundada',
          'sync_status': 'pending',
        },
      ],
      pregnancies: [_pregnancy],
    );
    await openAnc(tester,
        repository: repository, serverAvailable: false, patientId: null);

    final fields =
        tester.widgetList<TextFormField>(find.byType(TextFormField)).toList();
    fields[3].controller?.text = '118';
    fields[4].controller?.text = '76';
    fields[5].controller?.text = '78';
    fields[6].controller?.text = '140';
    fields[7].controller?.text = '60';
    fields[10].controller?.text = '88';
    await tester.ensureVisible(find.text('Save ANC Data'));
    await tester.tap(find.text('Save ANC Data'));
    await tester.pumpAndSettle();

    expect(repository.savedVisit?['patient_id'], 'patient-sonal-1');
    expect(repository.savedVisit?['pregnancy_id'], 'pregnancy-sonal-1');
    expect(repository.savedVisit?['systolic_bp'], 118);
  });
}

class _MemoryPatientRepository extends PatientRepository {
  final List<Map<String, Object?>> registrations;
  final List<Map<String, Object?>> pregnancies;
  Map<String, Object?>? savedVisit;

  _MemoryPatientRepository({
    List<Map<String, Object?>> registrations = const [],
    List<Map<String, Object?>> pregnancies = const [],
  })  : registrations = List.of(registrations),
        pregnancies = List.of(pregnancies);

  @override
  Future<List<Map<String, Object?>>> getRegistrations(
          {required String ownerUserId}) async =>
      registrations;

  @override
  Future<List<Map<String, Object?>>> getPregnancies(String patientId) async =>
      pregnancies;

  @override
  Future<List<Map<String, Object?>>> getAncVisits(String patientId) async =>
      const [];

  @override
  Future<String> saveAncVisit({required Map<String, Object?> values}) async {
    savedVisit = values;
    return 'anc-visit-test';
  }
}
