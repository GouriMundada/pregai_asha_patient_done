import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';
import '../session/user_session.dart';

/// Offline-first store for patient, pregnancy, ANC, nutrition, and sync data.
/// SQLite v1 rows are migrated in place and are never cleared.
class PatientRepository {
  static Database? _database;

  /// Convert only absent-email placeholders to SQL/JSON null. Valid addresses
  /// are trimmed and normalized without inventing a value.
  static Object? normalizeOptionalEmail(Object? value) {
    if (value == null) return null;
    if (value is! String) return value;
    final normalized = value.trim();
    if (normalized.isEmpty ||
        normalized.toLowerCase() == 'none' ||
        normalized.toLowerCase() == 'null') {
      return null;
    }
    return normalized.toLowerCase();
  }

  Future<Database> get database async {
    if (_database != null) return _database!;
    if (kIsWeb) databaseFactory = databaseFactoryFfiWeb;
    final dbPath =
        kIsWeb ? 'pregai.db' : join(await getDatabasesPath(), 'pregai.db');
    _database = await openDatabase(
      dbPath,
      version: 9,
      onCreate: (db, version) => _createSchema(db),
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) await _upgradeV1ToV2(db);
        if (oldVersion < 3) await _upgradeV2ToV3(db);
        if (oldVersion < 4) await _upgradeV3ToV4(db);
        if (oldVersion < 5) await _upgradeV4ToV5(db);
        if (oldVersion < 6) await _upgradeV5ToV6(db);
        if (oldVersion < 7) await _upgradeV6ToV7(db);
        if (oldVersion < 8) await _upgradeV7ToV8(db);
        if (oldVersion < 9) await _upgradeV8ToV9(db);
      },
    );
    await _database!
        .update('sync_queue', {'status': 'retry'}, where: "status = 'syncing'");
    return _database!;
  }

  static Future<void> _createSchema(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE patient_registrations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        record_uuid TEXT NOT NULL UNIQUE,
        owner_user_id TEXT,
        name TEXT NOT NULL,
        email TEXT,
        assigned_doctor_email TEXT,
        assigned_doctor_id TEXT,
        age INTEGER NOT NULL,
        phone TEXT NOT NULL,
        address TEXT NOT NULL,
        preferred_language TEXT NOT NULL,
        lmp TEXT NOT NULL,
        gestational_age_weeks INTEGER NOT NULL,
        edd TEXT NOT NULL,
        gravidity INTEGER NOT NULL,
        parity INTEGER NOT NULL,
        pregnancy_type TEXT NOT NULL,
        previous_preeclampsia INTEGER NOT NULL,
        previous_gdm INTEGER NOT NULL,
        previous_c_section INTEGER NOT NULL,
        emergency_contact_name TEXT,
        emergency_contact_phone TEXT,
        emergency_contact_relationship TEXT,
        notes TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending'
      )
    ''');
    await _createRelatedTables(db);
  }

  static Future<void> _createRelatedTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pregnancy_records (
        id TEXT PRIMARY KEY,
        patient_id TEXT NOT NULL,
        lmp TEXT NOT NULL,
        gestational_age_weeks INTEGER NOT NULL,
        edd TEXT NOT NULL,
        gravidity INTEGER NOT NULL,
        parity INTEGER NOT NULL,
        pregnancy_type TEXT NOT NULL,
        previous_preeclampsia INTEGER NOT NULL,
        previous_gestational_diabetes INTEGER NOT NULL,
        previous_c_section INTEGER NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending'
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS anc_visits (
        id TEXT PRIMARY KEY,
        patient_id TEXT NOT NULL,
        pregnancy_id TEXT NOT NULL,
        visit_date TEXT NOT NULL,
        visit_number INTEGER NOT NULL,
        gestational_age_weeks INTEGER NOT NULL,
        systolic_bp INTEGER NOT NULL,
        diastolic_bp INTEGER NOT NULL,
        maternal_heart_rate INTEGER,
        fetal_heart_rate INTEGER,
        weight REAL,
        temperature REAL,
        hemoglobin REAL,
        urine_protein TEXT,
        blood_glucose REAL,
        blood_glucose_type TEXT,
        symptoms TEXT,
        decreased_fetal_movement INTEGER,
        severe_headache_blurred_vision INTEGER,
        epigastric_ruq_pain INTEGER,
        vaginal_bleeding INTEGER,
        fluid_leakage INTEGER,
        notes TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending'
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS nutrition_preferences (
        patient_id TEXT PRIMARY KEY,
        budget_category TEXT,
        daily_budget_inr REAL,
        budget_period TEXT NOT NULL DEFAULT 'daily',
        dietary_pattern TEXT NOT NULL,
        allergies TEXT NOT NULL DEFAULT '[]',
        restrictions TEXT NOT NULL DEFAULT '[]',
        foods_to_avoid TEXT NOT NULL DEFAULT '',
        preferred_language TEXT NOT NULL DEFAULT 'English',
        food_preferences TEXT NOT NULL DEFAULT '[]',
        locally_available_foods TEXT NOT NULL DEFAULT '[]',
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending'
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_queue (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        record_type TEXT NOT NULL,
        record_id TEXT NOT NULL,
        owner_user_id TEXT,
        operation TEXT NOT NULL,
        payload TEXT NOT NULL,
        retry_count INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'pending',
        next_retry_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        last_error TEXT,
        UNIQUE(record_type, record_id, operation)
      )
    ''');
    await db.execute(
        'CREATE TABLE IF NOT EXISTS sync_metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS doctor_directory_cache (
        doctor_id TEXT PRIMARY KEY,
        snapshot_json TEXT NOT NULL,
        cached_at TEXT NOT NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS ix_sync_queue_pending ON sync_queue(status, next_retry_at, id)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS ix_pregnancy_patient ON pregnancy_records(patient_id)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS ix_anc_pregnancy ON anc_visits(pregnancy_id)');
  }

  static Future<void> _upgradeV2ToV3(Database db) async {
    await _createRelatedTables(db);
    final columns =
        await db.rawQuery('PRAGMA table_info(nutrition_preferences)');
    if (!columns.any((column) => column['name'] == 'budget_category')) {
      await db.execute(
          'ALTER TABLE nutrition_preferences ADD COLUMN budget_category TEXT');
    }
  }

  static Future<void> _upgradeV3ToV4(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info(sync_queue)');
    if (!columns.any((column) => column['name'] == 'owner_user_id')) {
      await db.execute('ALTER TABLE sync_queue ADD COLUMN owner_user_id TEXT');
    }
  }

  static Future<void> _upgradeV4ToV5(Database db) async {
    final columns =
        await db.rawQuery('PRAGMA table_info(patient_registrations)');
    if (!columns.any((column) => column['name'] == 'owner_user_id')) {
      await db.execute(
          'ALTER TABLE patient_registrations ADD COLUMN owner_user_id TEXT');
    }
  }

  static Future<void> _upgradeV5ToV6(Database db) async {
    await _createRelatedTables(db);
    final ownerUserId = UserSession.currentUserId;
    if (ownerUserId.isEmpty) return;

    await db.transaction((txn) async {
      // Earlier local schemas had no account owner. Bind those records to the
      // authenticated account active during the upgrade; all remote writes
      // still pass through the backend's normal role and ownership checks.
      await txn.update(
        'patient_registrations',
        {'owner_user_id': ownerUserId},
        where: 'owner_user_id IS NULL OR owner_user_id = ?',
        whereArgs: [''],
      );

      final patients = await txn.query(
        'patient_registrations',
        where: 'owner_user_id = ?',
        whereArgs: [ownerUserId],
      );
      for (final row in patients) {
        final patientId = row['record_uuid']?.toString();
        if (patientId == null || patientId.isEmpty) continue;

        if (row['sync_status'] != 'synced') {
          await _enqueue(txn, 'patient', patientId, {
            'id': patientId,
            'name': row['name'],
            'email': row['email'],
            'assigned_doctor_email': row['assigned_doctor_email'],
            'age': row['age'],
            'phone': row['phone'],
            'address': row['address'],
            'preferred_language': row['preferred_language'],
            'emergency_contact_name': row['emergency_contact_name'],
            'emergency_contact_phone': row['emergency_contact_phone'],
            'emergency_contact_relationship':
                row['emergency_contact_relationship'],
            'notes': row['notes'],
          });
        }

        final pregnancies = await txn.query(
          'pregnancy_records',
          where: 'patient_id = ?',
          whereArgs: [patientId],
        );
        for (final pregnancy in pregnancies) {
          final pregnancyId = pregnancy['id']?.toString();
          if (pregnancyId == null || pregnancyId.isEmpty) continue;
          if (pregnancy['sync_status'] != 'synced') {
            await _enqueue(txn, 'pregnancy', pregnancyId, {
              'id': pregnancyId,
              'patient_id': patientId,
              'lmp': pregnancy['lmp'],
              'gestational_age_weeks': pregnancy['gestational_age_weeks'],
              'edd': pregnancy['edd'],
              'gravidity': pregnancy['gravidity'],
              'parity': pregnancy['parity'],
              'pregnancy_type': pregnancy['pregnancy_type'],
              'previous_preeclampsia': pregnancy['previous_preeclampsia'] == 1,
              'previous_gestational_diabetes':
                  pregnancy['previous_gestational_diabetes'] == 1,
              'previous_c_section': pregnancy['previous_c_section'] == 1,
            });
          }

          final visits = await txn.query(
            'anc_visits',
            where: 'pregnancy_id = ?',
            whereArgs: [pregnancyId],
          );
          for (final visit in visits) {
            final visitId = visit['id']?.toString();
            if (visitId == null || visitId.isEmpty) continue;
            if (visit['sync_status'] == 'synced') continue;
            final payload = <String, Object?>{
              for (final entry in visit.entries)
                if (!const {
                  'created_at',
                  'updated_at',
                  'sync_status',
                }.contains(entry.key))
                  entry.key: entry.value,
            };
            for (final field in const [
              'decreased_fetal_movement',
              'severe_headache_blurred_vision',
              'epigastric_ruq_pain',
              'vaginal_bleeding',
              'fluid_leakage',
            ]) {
              final value = payload[field];
              if (value is int) payload[field] = value == 1;
            }
            await _enqueue(txn, 'anc_visit', visitId, payload);
          }
        }
      }

      // Existing outbox rows from before owner tracking can be attached via
      // the patient/pregnancy relationship without changing their payloads.
      await txn.rawUpdate(
        '''UPDATE sync_queue SET owner_user_id = ?
           WHERE owner_user_id IS NULL AND record_type = 'patient'
             AND record_id IN (
               SELECT record_uuid FROM patient_registrations WHERE owner_user_id = ?
             )''',
        [ownerUserId, ownerUserId],
      );
      await txn.rawUpdate(
        '''UPDATE sync_queue SET owner_user_id = ?
           WHERE owner_user_id IS NULL AND record_type = 'pregnancy'
             AND record_id IN (
               SELECT pr.id FROM pregnancy_records pr
               JOIN patient_registrations p ON p.record_uuid = pr.patient_id
               WHERE p.owner_user_id = ?
             )''',
        [ownerUserId, ownerUserId],
      );
      await txn.rawUpdate(
        '''UPDATE sync_queue SET owner_user_id = ?
           WHERE owner_user_id IS NULL AND record_type = 'anc_visit'
             AND record_id IN (
               SELECT av.id FROM anc_visits av
               JOIN patient_registrations p ON p.record_uuid = av.patient_id
               WHERE p.owner_user_id = ?
             )''',
        [ownerUserId, ownerUserId],
      );
    });
  }

  static Future<void> _upgradeV6ToV7(Database db) async {
    final columns =
        await db.rawQuery('PRAGMA table_info(patient_registrations)');
    if (!columns.any((column) => column['name'] == 'assigned_doctor_id')) {
      await db.execute(
          'ALTER TABLE patient_registrations ADD COLUMN assigned_doctor_id TEXT');
    }
  }

  static Future<void> _upgradeV7ToV8(Database db) async {
    final columns =
        await db.rawQuery('PRAGMA table_info(nutrition_preferences)');
    if (!columns.any((column) => column['name'] == 'foods_to_avoid')) {
      await db.execute(
          'ALTER TABLE nutrition_preferences ADD COLUMN foods_to_avoid TEXT NOT NULL DEFAULT \'\'');
    }
    if (!columns.any((column) => column['name'] == 'preferred_language')) {
      await db.execute(
          'ALTER TABLE nutrition_preferences ADD COLUMN preferred_language TEXT NOT NULL DEFAULT \'English\'');
    }
  }

  static Future<void> _upgradeV8ToV9(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS doctor_directory_cache (
        doctor_id TEXT PRIMARY KEY,
        snapshot_json TEXT NOT NULL,
        cached_at TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _upgradeV1ToV2(Database db) async {
    await db.execute(
        'ALTER TABLE patient_registrations ADD COLUMN record_uuid TEXT');
    await db.execute('ALTER TABLE patient_registrations ADD COLUMN email TEXT');
    await db.execute(
        'ALTER TABLE patient_registrations ADD COLUMN assigned_doctor_email TEXT');
    await db.execute(
        'ALTER TABLE patient_registrations ADD COLUMN created_at TEXT');
    await db.execute(
        'ALTER TABLE patient_registrations ADD COLUMN updated_at TEXT');
    await db.execute(
        "ALTER TABLE patient_registrations ADD COLUMN sync_status TEXT NOT NULL DEFAULT 'pending'");
    final oldRows = await db.query('patient_registrations');
    for (final row in oldRows) {
      final timestamp = DateTime.now().toUtc().toIso8601String();
      final patientId = _newId();
      await db.update(
          'patient_registrations',
          {
            'record_uuid': patientId,
            'created_at': timestamp,
            'updated_at': timestamp,
          },
          where: 'id = ?',
          whereArgs: [row['id']]);
      await _createRelatedTables(db);
      final pregnancyId = _newId();
      final lmp = _isoDate(row['lmp']?.toString());
      final edd = _isoDate(row['edd']?.toString());
      final pregnancy = <String, Object?>{
        'id': pregnancyId,
        'patient_id': patientId,
        'lmp': lmp,
        'gestational_age_weeks': row['gestational_age_weeks'],
        'edd': edd,
        'gravidity': row['gravidity'],
        'parity': row['parity'],
        'pregnancy_type': row['pregnancy_type'],
        'previous_preeclampsia': row['previous_preeclampsia'],
        'previous_gestational_diabetes': row['previous_gdm'],
        'previous_c_section': row['previous_c_section'],
        'created_at': timestamp,
        'updated_at': timestamp,
        'sync_status': 'pending',
      };
      await db.insert('pregnancy_records', pregnancy);
      final patientPayload = Map<String, Object?>.from(row)
        ..remove('id')
        ..remove('record_uuid')
        ..remove('created_at')
        ..remove('updated_at')
        ..remove('sync_status')
        ..['id'] = patientId;
      patientPayload['email'] = normalizeOptionalEmail(row['email']);
      await _enqueue(db, 'patient', patientId, patientPayload);
      final pregnancyPayload = Map<String, Object?>.from(pregnancy)
        ..remove('created_at')
        ..remove('updated_at')
        ..remove('sync_status')
        ..['previous_preeclampsia'] = row['previous_preeclampsia'] == true ||
            row['previous_preeclampsia'] == 1
        ..['previous_gestational_diabetes'] =
            row['previous_gdm'] == true || row['previous_gdm'] == 1
        ..['previous_c_section'] =
            row['previous_c_section'] == true || row['previous_c_section'] == 1;
      await _enqueue(db, 'pregnancy', pregnancyId, pregnancyPayload);
    }
    await db.execute(
        'CREATE UNIQUE INDEX IF NOT EXISTS uq_patient_registration_uuid ON patient_registrations(record_uuid)');
    await _createRelatedTables(db);
  }

  static String _newId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex =
        bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  static String? _isoDate(String? display) {
    if (display == null) return null;
    final parts = display.split('/');
    if (parts.length != 3) return display;
    return '${parts[2]}-${parts[1].padLeft(2, '0')}-${parts[0].padLeft(2, '0')}';
  }

  static Future<void> _enqueue(DatabaseExecutor db, String type, String id,
      Map<String, Object?> payload) async {
    final now = DateTime.now().toUtc().toIso8601String();
    final pending = await db.query('sync_queue',
        where: 'record_type = ? AND record_id = ? AND status IN (?, ?)',
        whereArgs: [type, id, 'pending', 'retry'],
        orderBy: 'id DESC',
        limit: 1);
    final queueValues = {
      'payload': jsonEncode(payload),
      'retry_count': 0,
      'status': 'pending',
      'next_retry_at': null,
      'updated_at': now,
      'last_error': null,
    };
    if (pending.isNotEmpty) {
      await db.update('sync_queue', queueValues,
          where: 'id = ?', whereArgs: [pending.first['id']]);
      return;
    }
    final inProgress = await db.query('sync_queue',
        where: 'record_type = ? AND record_id = ? AND operation = ?',
        whereArgs: [type, id, 'upsert'],
        limit: 1);
    final operation = inProgress.isEmpty
        ? 'upsert'
        : 'upsert_${DateTime.now().microsecondsSinceEpoch}_${Random.secure().nextInt(1 << 20)}';
    await db.insert(
        'sync_queue',
        {
          'record_type': type,
          'record_id': id,
          'owner_user_id': UserSession.currentUserId.isEmpty
              ? null
              : UserSession.currentUserId,
          'operation': operation,
          'payload': jsonEncode(payload),
          'retry_count': 0,
          'status': 'pending',
          'created_at': now,
          'updated_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String> saveRegistration({
    required String name,
    required int age,
    required String phone,
    required String address,
    required String preferredLanguage,
    required String lmp,
    required int gestationalAgeWeeks,
    required String edd,
    required int gravidity,
    required int parity,
    required String pregnancyType,
    required bool previousPreeclampsia,
    required bool previousGestationalDiabetes,
    required bool previousCSection,
    required String emergencyContactName,
    required String emergencyContactPhone,
    required String emergencyContactRelationship,
    required String notes,
    String email = '',
    String assignedDoctorEmail = '',
    String? assignedDoctorId,
  }) async {
    final db = await database;
    final now = DateTime.now().toUtc().toIso8601String();
    final patientId = _newId();
    final pregnancyId = _newId();
    final lmpIso = _isoDate(lmp)!;
    final eddIso = _isoDate(edd)!;
    await db.transaction((txn) async {
      final patient = <String, Object?>{
        'record_uuid': patientId,
        'owner_user_id': UserSession.currentUserId.isEmpty
            ? null
            : UserSession.currentUserId,
        'name': name.trim(),
        'email': normalizeOptionalEmail(email),
        'assigned_doctor_email': assignedDoctorEmail.trim().isEmpty
            ? null
            : assignedDoctorEmail.trim().toLowerCase(),
        'assigned_doctor_id': assignedDoctorId,
        'age': age,
        'phone': phone.trim(),
        'address': address.trim(),
        'preferred_language': preferredLanguage,
        'lmp': lmpIso,
        'gestational_age_weeks': gestationalAgeWeeks,
        'edd': eddIso,
        'gravidity': gravidity,
        'parity': parity,
        'pregnancy_type': pregnancyType,
        'previous_preeclampsia': previousPreeclampsia ? 1 : 0,
        'previous_gdm': previousGestationalDiabetes ? 1 : 0,
        'previous_c_section': previousCSection ? 1 : 0,
        'emergency_contact_name': emergencyContactName.trim(),
        'emergency_contact_phone': emergencyContactPhone.trim(),
        'emergency_contact_relationship': emergencyContactRelationship,
        'notes': notes.trim(),
        'created_at': now,
        'updated_at': now,
        'sync_status': 'pending',
      };
      await txn.insert('patient_registrations', patient);
      final patientPayload = <String, Object?>{
        'id': patientId,
        'name': patient['name'],
        'email': patient['email'],
        'assigned_doctor_id': patient['assigned_doctor_id'],
        'assigned_doctor_email': patient['assigned_doctor_email'],
        'age': age,
        'phone': patient['phone'],
        'address': patient['address'],
        'preferred_language': preferredLanguage,
        'emergency_contact_name': patient['emergency_contact_name'],
        'emergency_contact_phone': patient['emergency_contact_phone'],
        'emergency_contact_relationship': emergencyContactRelationship,
        'notes': patient['notes'],
      };
      final pregnancy = <String, Object?>{
        'id': pregnancyId,
        'patient_id': patientId,
        'lmp': lmpIso,
        'gestational_age_weeks': gestationalAgeWeeks,
        'edd': eddIso,
        'gravidity': gravidity,
        'parity': parity,
        'pregnancy_type':
            pregnancyType == 'twinsOrMore' ? 'twins_or_more' : pregnancyType,
        // SQLite stores Boolean flags as INTEGER values (1 or 0).
        'previous_preeclampsia': previousPreeclampsia ? 1 : 0,
        'previous_gestational_diabetes': previousGestationalDiabetes ? 1 : 0,
        'previous_c_section': previousCSection ? 1 : 0,
        'created_at': now,
        'updated_at': now,
        'sync_status': 'pending',
      };
      await txn.insert('pregnancy_records', pregnancy);
      final pregnancyPayload = <String, Object?>{
        'id': pregnancyId,
        'patient_id': patientId,
        'lmp': lmpIso,
        'gestational_age_weeks': gestationalAgeWeeks,
        'edd': eddIso,
        'gravidity': gravidity,
        'parity': parity,
        'pregnancy_type':
            pregnancyType == 'twinsOrMore' ? 'twins_or_more' : pregnancyType,
        'previous_preeclampsia': previousPreeclampsia,
        'previous_gestational_diabetes': previousGestationalDiabetes,
        'previous_c_section': previousCSection,
      };
      await _enqueue(txn, 'patient', patientId, patientPayload);
      await _enqueue(txn, 'pregnancy', pregnancyId, pregnancyPayload);
    });
    return patientId;
  }

  Future<List<Map<String, Object?>>> getRegistrations(
      {required String ownerUserId}) async {
    final db = await database;
    if (ownerUserId.isEmpty) return const [];
    return db.query('patient_registrations',
        where: 'owner_user_id = ?',
        whereArgs: [ownerUserId],
        orderBy: 'updated_at DESC');
  }

  /// Replace the non-clinical offline directory snapshot only with entries
  /// returned by the authenticated, server-filtered eligible-Doctor endpoint.
  Future<void> saveDoctorDirectoryCache(
      List<Map<String, dynamic>> doctors) async {
    final eligible = doctors.where((doctor) {
      final id = doctor['id']?.toString().trim() ?? '';
      final name = doctor['full_name']?.toString().trim() ?? '';
      return id.isNotEmpty &&
          name.isNotEmpty &&
          doctor['profile_approved'] == true;
    }).toList();
    final db = await database;
    final cachedAt = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      await txn.delete('doctor_directory_cache');
      for (final doctor in eligible) {
        await txn.insert('doctor_directory_cache', {
          'doctor_id': doctor['id'].toString(),
          'snapshot_json': jsonEncode(doctor),
          'cached_at': cachedAt,
        });
      }
    });
  }

  Future<List<Map<String, Object?>>> getDoctorDirectoryCache() async {
    final db = await database;
    return db.query('doctor_directory_cache', orderBy: 'doctor_id');
  }

  Future<Map<String, Object?>?> getRegistration(String patientId,
      {required String ownerUserId}) async {
    final db = await database;
    if (ownerUserId.isEmpty) return null;
    final rows = await db.query('patient_registrations',
        where: 'record_uuid = ? AND owner_user_id = ?',
        whereArgs: [patientId, ownerUserId],
        limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  /// Update a registration owned by this local account. When [queueSync] is
  /// true, the changed patient snapshot remains in the durable outbox.
  Future<bool> updateRegistration({
    required String patientId,
    required String ownerUserId,
    required Map<String, Object?> values,
    bool queueSync = true,
  }) async {
    if (patientId.isEmpty || ownerUserId.isEmpty) return false;
    final db = await database;
    final now = DateTime.now().toUtc().toIso8601String();
    return db.transaction((txn) async {
      final rows = await txn.query('patient_registrations',
          where: 'record_uuid = ? AND owner_user_id = ?',
          whereArgs: [patientId, ownerUserId],
          limit: 1);
      if (rows.isEmpty) return false;
      final existing = rows.first;
      const editable = {
        'name',
        'age',
        'phone',
        'address',
        'preferred_language',
        'assigned_doctor_id',
        'assigned_doctor_email',
      };
      final changes = <String, Object?>{
        for (final entry in values.entries)
          if (editable.contains(entry.key)) entry.key: entry.value,
        'updated_at': now,
        'sync_status': queueSync ? 'pending' : 'synced',
      };
      await txn.update('patient_registrations', changes,
          where: 'record_uuid = ? AND owner_user_id = ?',
          whereArgs: [patientId, ownerUserId]);
      if (queueSync) {
        final merged = <String, Object?>{
          'id': patientId,
          'name': changes['name'] ?? existing['name'],
          'age': changes['age'] ?? existing['age'],
          'phone': changes['phone'] ?? existing['phone'],
          'address': changes['address'] ?? existing['address'],
          'preferred_language':
              changes['preferred_language'] ?? existing['preferred_language'],
          'email': existing['email'],
          'assigned_doctor_id':
              changes['assigned_doctor_id'] ?? existing['assigned_doctor_id'],
          'emergency_contact_name': existing['emergency_contact_name'],
          'emergency_contact_phone': existing['emergency_contact_phone'],
          'emergency_contact_relationship':
              existing['emergency_contact_relationship'],
          'notes': existing['notes'],
        };
        if (merged['assigned_doctor_id'] == null) {
          merged['assigned_doctor_email'] = changes['assigned_doctor_email'] ??
              existing['assigned_doctor_email'];
        }
        await _enqueue(txn, 'patient', patientId, merged);
      }
      return true;
    });
  }

  /// Save or update one pregnancy without changing its stable identifier.
  /// Every local write and its sync queue entry commit atomically.
  Future<String> savePregnancy({
    String? pregnancyId,
    required String patientId,
    required String lmp,
    required int gestationalAgeWeeks,
    required String edd,
    required int gravidity,
    required int parity,
    required String pregnancyType,
    required bool previousPreeclampsia,
    required bool previousGestationalDiabetes,
    required bool previousCSection,
  }) async {
    final db = await database;
    final id = pregnancyId ?? _newId();
    final now = DateTime.now().toUtc().toIso8601String();
    final lmpIso = _isoDate(lmp)!;
    final eddIso = _isoDate(edd)!;
    final payload = <String, Object?>{
      'id': id,
      'patient_id': patientId,
      'lmp': lmpIso,
      'gestational_age_weeks': gestationalAgeWeeks,
      'edd': eddIso,
      'gravidity': gravidity,
      'parity': parity,
      'pregnancy_type': pregnancyType,
      'previous_preeclampsia': previousPreeclampsia,
      'previous_gestational_diabetes': previousGestationalDiabetes,
      'previous_c_section': previousCSection,
    };
    final record = <String, Object?>{
      ...payload,
      'previous_preeclampsia': previousPreeclampsia ? 1 : 0,
      'previous_gestational_diabetes': previousGestationalDiabetes ? 1 : 0,
      'previous_c_section': previousCSection ? 1 : 0,
      'created_at': now,
      'updated_at': now,
      'sync_status': 'pending',
    };
    await db.transaction((txn) async {
      if (pregnancyId != null) {
        final existing = await txn.query('pregnancy_records',
            where: 'id = ? AND patient_id = ?',
            whereArgs: [id, patientId],
            limit: 1);
        if (existing.isEmpty) {
          throw StateError('Pregnancy record does not belong to this patient.');
        }
        record.remove('created_at');
        await txn.update('pregnancy_records', record,
            where: 'id = ? AND patient_id = ?', whereArgs: [id, patientId]);
      } else {
        await txn.insert('pregnancy_records', record);
      }
      await _enqueue(txn, 'pregnancy', id, payload);
    });
    return id;
  }

  Future<Map<String, Object?>?> getRegistrationByEmail(String email,
      {required String ownerUserId}) async {
    final db = await database;
    if (ownerUserId.isEmpty) return null;
    final rows = await db.query('patient_registrations',
        where: 'lower(email) = ? AND owner_user_id = ?',
        whereArgs: [email.trim().toLowerCase(), ownerUserId],
        limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Map<String, Object?>>> getPregnancies(String patientId) async {
    final db = await database;
    return db.query('pregnancy_records',
        where: 'patient_id = ?',
        whereArgs: [patientId],
        orderBy: 'created_at DESC');
  }

  Future<List<Map<String, Object?>>> getAncVisits(String patientId) async {
    final db = await database;
    return db.query('anc_visits',
        where: 'patient_id = ?',
        whereArgs: [patientId],
        orderBy: 'visit_date DESC');
  }

  Future<Map<String, Object?>?> getNutritionPreference(String patientId) async {
    final db = await database;
    final rows = await db.query('nutrition_preferences',
        where: 'patient_id = ?', whereArgs: [patientId], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> saveNutritionPreference(Map<String, Object?> values) async {
    final db = await database;
    final payload = Map<String, Object?>.from(values)..remove('sync_status');
    await db.transaction((txn) async {
      await txn.insert('nutrition_preferences', values,
          conflictAlgorithm: ConflictAlgorithm.replace);
      await _enqueue(txn, 'nutrition_preference',
          values['patient_id']!.toString(), payload);
    });
  }

  Future<void> cacheNutritionPreference(Map<String, Object?> values) async {
    final db = await database;
    await db.insert('nutrition_preferences', values,
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String> saveAncVisit({required Map<String, Object?> values}) async {
    final db = await database;
    final id = (values['id'] as String?) ?? _newId();
    final now = DateTime.now().toUtc().toIso8601String();
    final payload = <String, Object?>{...values, 'id': id};
    final record = <String, Object?>{
      ...payload.map((key, value) =>
          MapEntry(key, value is bool ? (value ? 1 : 0) : value)),
      'created_at': now,
      'updated_at': now,
      'sync_status': 'pending',
    };
    await db.transaction((txn) async {
      await txn.insert('anc_visits', record,
          conflictAlgorithm: ConflictAlgorithm.replace);
      await _enqueue(txn, 'anc_visit', id, payload);
    });
    return id;
  }

  Future<int> pendingSyncCount(
      {String? ownerUserId, String? recordType}) async {
    final db = await database;
    final filters = <String>[
      "status IN ('pending', 'retry', 'syncing', 'failed')",
    ];
    final args = <Object?>[];
    if (ownerUserId != null) {
      filters.add('owner_user_id = ?');
      args.add(ownerUserId);
    }
    if (recordType != null) {
      final types = recordType.split('|');
      filters
          .add('record_type IN (${List.filled(types.length, '?').join(',')})');
      args.addAll(types);
    }
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS count FROM sync_queue WHERE ${filters.join(' AND ')}',
      args,
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<bool> hasRetryableJobs(String ownerUserId,
      {String? recordType}) async {
    if (ownerUserId.isEmpty) return false;
    final db = await database;
    final types = recordType?.split('|');
    final rows = await db.rawQuery(
      "SELECT 1 FROM sync_queue WHERE owner_user_id = ? AND status IN ('pending', 'retry')${types == null ? '' : ' AND record_type IN (${List.filled(types.length, '?').join(',')})'} LIMIT 1",
      [ownerUserId, ...?types],
    );
    return rows.isNotEmpty;
  }

  Future<Duration?> nextSyncRetryDelay(String ownerUserId,
      {String? recordType}) async {
    if (ownerUserId.isEmpty) return null;
    final db = await database;
    final types = recordType?.split('|');
    final rows = await db.query(
      'sync_queue',
      columns: ['next_retry_at'],
      where:
          "owner_user_id = ? AND status IN ('pending', 'retry')${types == null ? '' : ' AND record_type IN (${List.filled(types.length, '?').join(',')})'}",
      whereArgs: [ownerUserId, ...?types],
      orderBy: 'next_retry_at IS NOT NULL, next_retry_at',
      limit: 1,
    );
    if (rows.isEmpty || rows.first['next_retry_at'] == null) {
      return rows.isEmpty ? null : Duration.zero;
    }
    final due = DateTime.tryParse(rows.first['next_retry_at'].toString());
    if (due == null) return const Duration(seconds: 30);
    final delay = due.toUtc().difference(DateTime.now().toUtc());
    return delay.isNegative ? Duration.zero : delay;
  }

  Future<int> recoverInterruptedSyncJobs({
    required String ownerUserId,
    Duration lease = const Duration(minutes: 2),
  }) async {
    if (ownerUserId.isEmpty) return 0;
    final db = await database;
    final cutoff = DateTime.now().toUtc().subtract(lease).toIso8601String();
    final stale = await db.query(
      'sync_queue',
      columns: ['id', 'retry_count'],
      where: "owner_user_id = ? AND status = 'syncing' AND updated_at < ?",
      whereArgs: [ownerUserId, cutoff],
    );
    for (final row in stale) {
      await markSyncFailed(
        row['id'] as int,
        row['retry_count'] as int,
        'A synchronization was interrupted. The saved record will be retried.',
      );
    }
    return stale.length;
  }

  Future<List<Map<String, Object?>>> pendingSyncJobs(
      {int limit = 20, required String ownerUserId, String? recordType}) async {
    final db = await database;
    final types = recordType?.split('|');
    return db.query(
      'sync_queue',
      where:
          "owner_user_id = ? AND status IN ('pending', 'retry') AND (next_retry_at IS NULL OR next_retry_at <= ?)${types == null ? '' : ' AND record_type IN (${List.filled(types.length, '?').join(',')})'}",
      whereArgs: [
        ownerUserId,
        DateTime.now().toUtc().toIso8601String(),
        ...?types,
      ],
      orderBy:
          "CASE record_type WHEN 'patient' THEN 0 WHEN 'pregnancy' THEN 1 WHEN 'anc_visit' THEN 2 ELSE 3 END, id",
      limit: limit,
    );
  }

  Future<bool> claimSyncJob(int jobId) async {
    final db = await database;
    final count = await db.update(
        'sync_queue',
        {
          'status': 'syncing',
          'updated_at': DateTime.now().toUtc().toIso8601String()
        },
        where: 'id = ? AND status IN (?, ?)',
        whereArgs: [jobId, 'pending', 'retry']);
    return count == 1;
  }

  Future<void> updateSyncJobPayload(
      int jobId, Map<String, dynamic> payload) async {
    final db = await database;
    await db.update(
      'sync_queue',
      {
        'payload': jsonEncode(payload),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: "id = ? AND status = 'syncing'",
      whereArgs: [jobId],
    );
  }

  Future<void> normalizeLocalPatientEmailPlaceholder(String patientId) async {
    if (patientId.isEmpty) return;
    final db = await database;
    await db.update(
      'patient_registrations',
      {'email': null},
      where:
          "record_uuid = ? AND email IS NOT NULL AND lower(trim(email)) IN ('none', 'null', '')",
      whereArgs: [patientId],
    );
  }

  /// Parent records must be server-confirmed before dependent jobs are sent.
  Future<bool> syncDependenciesSatisfied(
      String recordType, Map<String, dynamic> payload,
      {required String ownerUserId}) async {
    if (recordType == 'patient') return true;
    if (ownerUserId.isEmpty) return false;
    final db = await database;
    if (recordType == 'pregnancy') {
      final patientId = payload['patient_id']?.toString();
      if (patientId == null || patientId.isEmpty) return false;
      final parents = await db.query(
        'patient_registrations',
        columns: ['sync_status'],
        where: 'record_uuid = ? AND owner_user_id = ?',
        whereArgs: [patientId, ownerUserId],
        limit: 1,
      );
      // No owner-scoped local registration means this may be an existing
      // server patient. Let the authorized endpoint verify that relationship.
      return parents.isEmpty || parents.first['sync_status'] == 'synced';
    }
    if (recordType == 'anc_visit') {
      final pregnancyId = payload['pregnancy_id']?.toString();
      if (pregnancyId == null || pregnancyId.isEmpty) return false;
      final pregnancies = await db.query(
        'pregnancy_records',
        columns: ['patient_id', 'sync_status'],
        where: 'id = ?',
        whereArgs: [pregnancyId],
        limit: 1,
      );
      if (pregnancies.isEmpty) {
        // Existing server pregnancies are validated by the endpoint.
        return true;
      }
      if (pregnancies.first['sync_status'] != 'synced') {
        return false;
      }
      final patientId = pregnancies.first['patient_id']?.toString();
      if (patientId == null || patientId.isEmpty) return false;
      final parents = await db.query(
        'patient_registrations',
        columns: ['sync_status'],
        where: 'record_uuid = ? AND owner_user_id = ?',
        whereArgs: [patientId, ownerUserId],
        limit: 1,
      );
      return parents.isEmpty || parents.first['sync_status'] == 'synced';
    }
    return true;
  }

  Future<void> retryFailedSyncJobs({required String ownerUserId}) async {
    if (ownerUserId.isEmpty) return;
    final db = await database;
    await db.update(
        'sync_queue',
        {
          'status': 'retry',
          'retry_count': 0,
          'next_retry_at': null,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
          'last_error': null,
        },
        where: "owner_user_id = ? AND status = 'failed'",
        whereArgs: [ownerUserId]);
  }

  Future<String?> lastSuccessfulSync({required String ownerUserId}) async {
    if (ownerUserId.isEmpty) return null;
    final db = await database;
    final rows = await db.query('sync_metadata',
        where: 'key = ?',
        // Earlier versions updated this key after each record, so it could
        // reflect only a partial batch. Keep it intact, but read only the
        // completion-level key written by recordSuccessfulSync.
        whereArgs: ['last_completed_sync:$ownerUserId'],
        limit: 1);
    return rows.isEmpty ? null : rows.first['value']?.toString();
  }

  Future<void> recordSuccessfulSync({
    required String ownerUserId,
    DateTime? completedAt,
  }) async {
    if (ownerUserId.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      final pending = await txn.query(
        'sync_queue',
        columns: ['id'],
        where:
            "owner_user_id = ? AND status IN ('pending', 'retry', 'syncing', 'failed')",
        whereArgs: [ownerUserId],
        limit: 1,
      );
      if (pending.isNotEmpty) return;
      await txn.insert(
        'sync_metadata',
        {
          'key': 'last_completed_sync:$ownerUserId',
          'value':
              (completedAt ?? DateTime.now().toUtc()).toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  Future<void> markSynchronized(int jobId, String recordType, String recordId,
      {required String ownerUserId}) async {
    final db = await database;
    final now = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      await txn.delete('sync_queue', where: 'id = ?', whereArgs: [jobId]);
      final table = switch (recordType) {
        'patient' => 'patient_registrations',
        'pregnancy' => 'pregnancy_records',
        'anc_visit' => 'anc_visits',
        'nutrition_preference' => 'nutrition_preferences',
        _ => null,
      };
      final idColumn = recordType == 'patient'
          ? 'record_uuid'
          : recordType == 'nutrition_preference'
              ? 'patient_id'
              : 'id';
      if (table != null) {
        await txn.update(table, {'sync_status': 'synced', 'updated_at': now},
            where: '$idColumn = ?', whereArgs: [recordId]);
      }
      if (recordType == 'patient') {
        await txn.update(
          'patient_registrations',
          {'email': null},
          where:
              "record_uuid = ? AND email IS NOT NULL AND lower(trim(email)) IN ('none', 'null', '')",
          whereArgs: [recordId],
        );
      }
    });
  }

  Future<void> markSyncFailed(int jobId, int retryCount, String safeError,
      {bool permanent = false}) async {
    final db = await database;
    final delaySeconds = min(3600, 2 << min(retryCount, 10));
    final now = DateTime.now().toUtc();
    final exhausted = permanent || retryCount + 1 >= 8;
    await db.update(
        'sync_queue',
        {
          'retry_count': retryCount + 1,
          'status': exhausted ? 'failed' : 'retry',
          'next_retry_at': exhausted
              ? null
              : now.add(Duration(seconds: delaySeconds)).toIso8601String(),
          'updated_at': now.toIso8601String(),
          'last_error': safeError,
        },
        where: 'id = ?',
        whereArgs: [jobId]);
  }

  /// Create an identity-bound snapshot of this account's offline records.
  Future<Map<String, Object?>> createBackup(
      {required String ownerUserId}) async {
    if (ownerUserId.isEmpty) {
      throw StateError('Sign in before creating a backup.');
    }
    final db = await database;
    final patients = await db.query('patient_registrations',
        where: 'owner_user_id = ?', whereArgs: [ownerUserId]);
    final ids =
        patients.map((row) => row['record_uuid']).whereType<String>().toList();
    Future<List<Map<String, Object?>>> related(
        String table, String column) async {
      if (ids.isEmpty) return [];
      final placeholders = List.filled(ids.length, '?').join(',');
      return db.rawQuery(
          'SELECT * FROM $table WHERE $column IN ($placeholders)', ids);
    }

    return {
      'format': 'pregai-local-backup',
      'version': 1,
      'owner_user_id': ownerUserId,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'patient_registrations': patients,
      'pregnancy_records': await related('pregnancy_records', 'patient_id'),
      'anc_visits': await related('anc_visits', 'patient_id'),
      'nutrition_preferences':
          await related('nutrition_preferences', 'patient_id'),
      'sync_queue': await db.query('sync_queue',
          where: 'owner_user_id = ?', whereArgs: [ownerUserId]),
    };
  }

  /// Validate and merge a backup without replacing any existing row.
  Future<int> restoreBackup(String raw, {required String ownerUserId}) async {
    if (ownerUserId.isEmpty) {
      throw StateError('Sign in before restoring a backup.');
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic> ||
        decoded['format'] != 'pregai-local-backup' ||
        decoded['version'] != 1 ||
        decoded['owner_user_id'] != ownerUserId) {
      throw const FormatException('Invalid backup file.');
    }
    const tables = [
      'patient_registrations',
      'pregnancy_records',
      'anc_visits',
      'nutrition_preferences',
      'sync_queue'
    ];
    final rowsByTable = <String, List<Map<String, Object?>>>{};
    for (final table in tables) {
      final rows = decoded[table];
      if (rows is! List || rows.any((row) => row is! Map)) {
        throw const FormatException('Invalid backup file.');
      }
      rowsByTable[table] =
          rows.map((row) => Map<String, Object?>.from(row as Map)).toList();
    }
    final patientIds = rowsByTable['patient_registrations']!
        .map((row) => row['record_uuid'])
        .whereType<String>()
        .toSet();
    if (patientIds.length != rowsByTable['patient_registrations']!.length ||
        rowsByTable['patient_registrations']!.any(
            (row) => row['name'] is! String || row['record_uuid'] is! String)) {
      throw const FormatException('Invalid backup file.');
    }
    final pregnancyRows = rowsByTable['pregnancy_records']!;
    final pregnancyIds =
        pregnancyRows.map((row) => row['id']).whereType<String>().toSet();
    if (pregnancyIds.length != pregnancyRows.length ||
        pregnancyRows.any((row) =>
            row['patient_id'] is! String ||
            !patientIds.contains(row['patient_id']))) {
      throw const FormatException('Invalid backup file.');
    }
    for (final table in [
      'pregnancy_records',
      'anc_visits',
      'nutrition_preferences'
    ]) {
      if (rowsByTable[table]!
          .any((row) => !patientIds.contains(row['patient_id']))) {
        throw const FormatException(
            'Backup contains records without a patient.');
      }
    }
    if (rowsByTable['anc_visits']!.any((row) =>
        row['id'] is! String ||
        row['pregnancy_id'] is! String ||
        !pregnancyIds.contains(row['pregnancy_id']))) {
      throw const FormatException(
          'Backup contains a visit without a pregnancy.');
    }
    for (final row in rowsByTable['sync_queue']!) {
      if (row['owner_user_id'] != ownerUserId ||
          !const {'patient', 'pregnancy', 'anc_visit', 'nutrition_preference'}
              .contains(row['record_type']) ||
          !const {'pending', 'retry', 'failed', 'syncing'}
              .contains(row['status']) ||
          row['payload'] is! String ||
          jsonDecode(row['payload'] as String) is! Map) {
        throw const FormatException('Invalid backup file.');
      }
    }
    final db = await database;
    var imported = 0;
    await db.transaction((txn) async {
      final existing = await txn.query('patient_registrations',
          columns: ['record_uuid'],
          where: 'owner_user_id = ?',
          whereArgs: [ownerUserId]);
      final availablePatients =
          existing.map((row) => row['record_uuid'] as String).toSet();
      for (final table in tables) {
        for (final original in rowsByTable[table]!) {
          final row = Map<String, Object?>.from(original);
          if (table == 'patient_registrations') {
            if (row['owner_user_id'] != ownerUserId) {
              throw const FormatException('Backup account does not match.');
            }
            if (availablePatients.contains(row['record_uuid'])) continue;
            availablePatients.add(row['record_uuid'] as String);
          } else if (table == 'sync_queue') {
            if (row['owner_user_id'] != ownerUserId) {
              throw const FormatException('Backup account does not match.');
            }
            if (row['status'] == 'syncing') row['status'] = 'retry';
            row.remove('id');
          } else if (table == 'nutrition_preferences') {
            if (!availablePatients.contains(row['patient_id'])) continue;
          } else if (!availablePatients.contains(row['patient_id'])) {
            continue;
          }
          if (table == 'patient_registrations') {
            row['owner_user_id'] = ownerUserId;
            row.remove('id');
          }
          if (table == 'sync_queue') {
            row.remove('id');
            await txn.insert(table, row,
                conflictAlgorithm: ConflictAlgorithm.ignore);
          } else {
            final result = await txn.insert(table, row,
                conflictAlgorithm: ConflictAlgorithm.ignore);
            if (result != 0) imported++;
            // Existing record conflicts are intentionally skipped, never replaced.
          }
        }
      }
    });
    return imported;
  }
}
