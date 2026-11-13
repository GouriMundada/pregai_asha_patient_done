import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/patient_repository.dart';
import '../localization/app_language.dart';
import '../services/backup_export.dart';
import '../session/user_session.dart';
import '../theme/app_theme.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  final _backupJson = TextEditingController();
  final _restoreJson = TextEditingController();
  bool _busy = false;
  String? _status;

  String _t(String value) => AppLanguage.instance.translate(value);

  Future<void> _createBackup() async {
    setState(() => _busy = true);
    try {
      final backup = await PatientRepository()
          .createBackup(ownerUserId: UserSession.currentUserId);
      _backupJson.text = const JsonEncoder.withIndent('  ').convert(backup);
      final downloaded = await downloadBackupFile(_backupJson.text);
      if (!downloaded) {
        await Clipboard.setData(ClipboardData(text: _backupJson.text));
      }
      if (mounted) {
        setState(() => _status = _t(downloaded
            ? 'Backup file downloaded.'
            : 'Backup JSON copied to clipboard.'));
      }
    } catch (_) {
      if (mounted) setState(() => _status = _t('Backup creation failed.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreBackup() async {
    if (_restoreJson.text.trim().isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_t('Restore Backup')),
        content: Text(_t(
            'Restore backup by merging records. Existing records will not be overwritten.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(_t('Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(_t('Restore'))),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      final count = await PatientRepository().restoreBackup(
        _restoreJson.text,
        ownerUserId: UserSession.currentUserId,
      );
      if (mounted) {
        setState(() => _status = '${_t('Restore completed.')} $count');
      }
    } catch (_) {
      if (mounted) {
        setState(
            () => _status = _t('Invalid backup file. No data was changed.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _backupJson.dispose();
    _restoreJson.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Scaffold(
      appBar: AppBar(title: Text(_t('Backup'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppMetrics.spaceL),
          children: [
            Text(_t(
                'Create a private backup of this account’s offline records. The JSON is copied to your clipboard for saving in a secure location.')),
            const SizedBox(height: AppMetrics.spaceM),
            FilledButton.icon(
              onPressed: _busy ? null : _createBackup,
              icon: const Icon(Icons.backup_outlined),
              label: Text(_t('Create Backup')),
            ),
            if (_backupJson.text.isNotEmpty) ...[
              const SizedBox(height: AppMetrics.spaceM),
              TextField(
                  controller: _backupJson,
                  readOnly: true,
                  minLines: 4,
                  maxLines: 10),
              TextButton.icon(
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: _backupJson.text)),
                icon: const Icon(Icons.copy),
                label: Text(_t('Copy Backup JSON')),
              ),
            ],
            const Divider(height: 40),
            Text(_t('Restore Backup')),
            const SizedBox(height: AppMetrics.spaceS),
            TextField(
              controller: _restoreJson,
              minLines: 5,
              maxLines: 10,
              decoration: InputDecoration(labelText: _t('Paste backup JSON')),
            ),
            const SizedBox(height: AppMetrics.spaceM),
            OutlinedButton.icon(
              onPressed: _busy ? null : _restoreBackup,
              icon: const Icon(Icons.restore),
              label: Text(_t('Restore')),
            ),
            if (_busy) const LinearProgressIndicator(color: AppColors.primary),
            if (_status != null) ...[
              const SizedBox(height: AppMetrics.spaceM),
              Text(_status!),
            ],
          ],
        ),
      ),
    );
  }
}
