import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pregai/data/patient_repository.dart';
import 'package:pregai/services/auth_api.dart';
import 'package:pregai/screens/sync_screen.dart';
import 'package:pregai/session/user_session.dart';

void main() {
  testWidgets('uses backend health even without a connectivity signal',
      (tester) async {
    var backendChecks = 0;
    await _pumpSyncScreen(
      tester,
      backend: true,
      onBackendCheck: () => backendChecks++,
    );

    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Offline'), findsNothing);
    expect(backendChecks, 1);
  });

  test('health endpoint requires reported database availability', () async {
    AuthApi.clientOverride = MockClient((request) async {
      expect(request.url.path, '/api/health');
      return http.Response(
        '{"status":"success","data":{"database_available":true}}',
        200,
      );
    });
    expect(await AuthApi.serverHealthy(), isTrue);

    AuthApi.clientOverride = MockClient((_) async => http.Response(
          '{"status":"success","data":{"database_available":false}}',
          200,
        ));
    expect(await AuthApi.serverHealthy(), isFalse);

    AuthApi.clientOverride = MockClient((_) async => http.Response(
          '{"status":"error","data":{"database_available":false}}',
          503,
        ));
    expect(await AuthApi.serverHealthy(), isFalse);
    AuthApi.clientOverride = null;
  });

  testWidgets('reports Offline when backend health check fails',
      (tester) async {
    await _pumpSyncScreen(
      tester,
      backend: false,
    );

    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('Backend unavailable'), findsNothing);
  });

  testWidgets('reports Online when configured backend health succeeds',
      (tester) async {
    await _pumpSyncScreen(
      tester,
      backend: true,
    );

    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Online / Connected'), findsNothing);
  });

  testWidgets('updates status automatically as connectivity changes',
      (tester) async {
    final changes = StreamController<List<ConnectivityResult>>();
    var backend = false;
    await _pumpSyncScreen(
      tester,
      connectivityChanges: changes.stream,
      backendCheck: () async => backend,
    );
    expect(find.text('Offline'), findsOneWidget);

    changes.add([ConnectivityResult.wifi]);
    await tester.pumpAndSettle();
    expect(find.text('Offline'), findsOneWidget);

    backend = true;
    changes.add([ConnectivityResult.wifi]);
    await tester.pumpAndSettle();
    expect(find.text('Online'), findsOneWidget);

    await changes.close();
  });

  testWidgets('manual refresh rechecks configured backend', (tester) async {
    var backend = false;
    await _pumpSyncScreen(
      tester,
      backendCheck: () async => backend,
    );
    expect(find.text('Offline'), findsOneWidget);

    backend = true;
    await tester.tap(find.byTooltip('Check server connection'));
    await tester.pumpAndSettle();
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Sync Now'), findsOneWidget);
  });

  testWidgets('refreshes backend health when the app resumes', (tester) async {
    var backend = false;
    await _pumpSyncScreen(tester, backendCheck: () async => backend);
    expect(find.text('Offline'), findsOneWidget);
    backend = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Online'), findsOneWidget);
  });

  testWidgets('sync cards and button fit narrow, mobile and desktop widths',
      (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repository = _StatusRepository(
      pending: 123456,
      lastSync: '2026-12-11T16:55:00.000Z',
    );
    for (final width in [320.0, 390.0, 1280.0]) {
      await tester.binding.setSurfaceSize(Size(width, 900));
      await _pumpSyncScreen(
        tester,
        backend: false,
        repository: repository,
      );

      expect(find.text('Current Status'), findsOneWidget);
      expect(find.text('Offline'), findsOneWidget);
      expect(find.textContaining('2026'), findsOneWidget);
      expect(find.textContaining('123456'), findsOneWidget);
      expect(find.text('Sync Now'), findsOneWidget);
      expect(tester.takeException(), isNull,
          reason: 'Layout overflow at width $width');
      final buttonRect = tester.getRect(find.text('Sync Now'));
      expect(buttonRect.left, greaterThanOrEqualTo(0));
      expect(buttonRect.right, lessThanOrEqualTo(width));
    }
  });
}

Future<void> _pumpSyncScreen(
  WidgetTester tester, {
  Stream<List<ConnectivityResult>>? connectivityChanges,
  bool backend = false,
  Future<bool> Function()? backendCheck,
  void Function()? onBackendCheck,
  _StatusRepository? repository,
}) async {
  UserSession.currentRole = UserRole.ashaWorker;
  UserSession.currentUserId = 'asha-status-test';
  await tester.pumpWidget(MaterialApp(
    home: SyncScreen(
      repository: repository ?? _StatusRepository(),
      connectivityChanges: connectivityChanges,
      backendCheck: backendCheck ??
          () async {
            onBackendCheck?.call();
            return backend;
          },
    ),
  ));
  await tester.pumpAndSettle();
}

class _StatusRepository extends PatientRepository {
  final int pending;
  final String? lastSync;

  _StatusRepository({this.pending = 0, this.lastSync});

  @override
  Future<int> pendingSyncCount(
          {String? ownerUserId, String? recordType}) async =>
      pending;

  @override
  Future<String?> lastSuccessfulSync({required String ownerUserId}) async =>
      lastSync;
}
