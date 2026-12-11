import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../models/nutrition_profile.dart';
import '../services/auth_api.dart';
import '../services/sync_service.dart';
import '../session/user_session.dart';
import 'patient_repository.dart';

/// Persists patient-specific nutrition preferences in the local SQLite store.
/// Preferences are stored locally first and synchronized through the existing
/// identity-bound outbox.
class NutritionStore {
  NutritionStore._();

  static PatientRepository _repository = PatientRepository();
  static final Map<String, NutritionProfile> _profilesByPatientId = {};

  /// Replaces the local repository in focused tests and clears its cache.
  @visibleForTesting
  static void useRepositoryForTesting(PatientRepository repository) {
    _repository = repository;
    _profilesByPatientId.clear();
  }

  static Future<NutritionProfile?> profileFor(String patientId) async {
    var localRow = await _repository.getNutritionPreference(patientId);
    if (localRow?['sync_status'] == 'local_only') {
      final migrated = Map<String, Object?>.from(localRow!)
        ..['sync_status'] = 'pending';
      await _repository.saveNutritionPreference(migrated);
      localRow = migrated;
      if (UserSession.accessToken != null) {
        await SyncService.syncPending();
        localRow = await _repository.getNutritionPreference(patientId);
      }
    }
    final hasLocalChanges = localRow != null &&
        (localRow['sync_status'] == 'pending' ||
            localRow['sync_status'] == 'local_only' ||
            localRow['sync_status'] == 'retry' ||
            localRow['sync_status'] == 'failed');
    if (UserSession.accessToken != null && !hasLocalChanges) {
      try {
        final remote = await AuthApi.getNutritionPreference(patientId);
        if (remote != null) {
          remote['sync_status'] = 'synced';
          await _repository
              .cacheNutritionPreference(remote.cast<String, Object?>());
          localRow = remote.cast<String, Object?>();
          _profilesByPatientId.remove(patientId);
        }
      } on Exception {
        // Offline reads continue from the patient-scoped SQLite copy.
      }
    }
    final cached = _profilesByPatientId[patientId];
    if (cached != null) return cached;
    final row = localRow;
    if (row == null) return null;
    final profile = NutritionProfile(
      patientId: patientId,
      budget: FoodBudget.values.firstWhere(
          (value) => value.name == row['budget_category'],
          orElse: () => FoodBudget.low),
      dietaryPattern: DietaryPattern.values.firstWhere(
          (value) => value.name == row['dietary_pattern'],
          orElse: () => DietaryPattern.vegetarian),
      foodPreferences: _decodeList(row['food_preferences']),
      locallyAvailableFoods: _decodeList(row['locally_available_foods']),
      allergies: _decodeText(row['allergies']),
      restrictions: _decodeText(row['restrictions']),
      foodsToAvoid: _decodeText(row['foods_to_avoid']),
      preferredLanguage: row['preferred_language']?.toString() ?? 'English',
      syncStatus: row['sync_status']?.toString() ?? 'synced',
      updatedAt: DateTime.tryParse(row['updated_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
    _profilesByPatientId[patientId] = profile;
    return profile;
  }

  static List<String> _decodeList(Object? value) {
    try {
      final decoded = jsonDecode(value?.toString() ?? '[]');
      return decoded is List ? decoded.whereType<String>().toList() : const [];
    } on FormatException {
      return const [];
    }
  }

  static String _decodeText(Object? value) {
    final raw = value?.toString().trim() ?? '';
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<String>().join(', ');
      }
    } on FormatException {
      // Current rows store these as plain comma-separated text.
    }
    return raw == '[]' ? '' : raw;
  }

  static Future<void> save(NutritionProfile profile) async {
    final updatedAt = profile.updatedAt.toUtc().toIso8601String();
    await _repository.saveNutritionPreference({
      'patient_id': profile.patientId,
      'budget_category': profile.budget.name,
      'daily_budget_inr': null,
      'budget_period': 'daily',
      'dietary_pattern': profile.dietaryPattern.name,
      'allergies': profile.allergies,
      'restrictions': profile.restrictions,
      'foods_to_avoid': profile.foodsToAvoid,
      'preferred_language': profile.preferredLanguage,
      'food_preferences': jsonEncode(profile.foodPreferences),
      'locally_available_foods': jsonEncode(profile.locallyAvailableFoods),
      'updated_at': updatedAt,
      'sync_status': 'pending',
    });
    _profilesByPatientId[profile.patientId] =
        profile.copyWith(syncStatus: 'pending');
    if (UserSession.accessToken != null) {
      await SyncService.syncPending();
      final saved = await _repository.getNutritionPreference(profile.patientId);
      _profilesByPatientId[profile.patientId] =
          _profilesByPatientId[profile.patientId]!.copyWith(
              syncStatus: saved?['sync_status']?.toString() ?? 'pending');
    }
  }

  static Future<NutritionProfile?> refreshSyncStatus(String patientId) async {
    final row = await _repository.getNutritionPreference(patientId);
    final profile = _profilesByPatientId[patientId];
    if (profile == null || row == null) return profile;
    final refreshed = profile.copyWith(
        syncStatus: row['sync_status']?.toString() ?? profile.syncStatus);
    _profilesByPatientId[patientId] = refreshed;
    return refreshed;
  }
}
