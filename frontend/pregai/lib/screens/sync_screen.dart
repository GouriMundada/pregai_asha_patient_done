import 'package:flutter/material.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'dart:async';
import '../localization/app_language.dart';
import '../data/patient_repository.dart';
import '../services/sync_service.dart';
import '../session/user_session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';

class SyncScreen extends StatefulWidget {
  final PatientRepository? repository;
  final Stream<List<ConnectivityResult>>? connectivityChanges;
  final Future<bool> Function()? backendCheck;

  const SyncScreen({
    super.key,
    this.repository,
    this.connectivityChanges,
    this.backendCheck,
  });

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> with WidgetsBindingObserver {
  bool _isSyncing = false;
  bool _isOnline = false;
  int _pendingRecords = 0;
  String _lastSync = 'Never synced';
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  int _statusRequest = 0;

  PatientRepository get _repository => widget.repository ?? PatientRepository();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _connectivitySubscription =
        (widget.connectivityChanges ?? Connectivity().onConnectivityChanged)
            .listen((_) => _refreshStatus());
    _refreshStatus();
  }

  @override
  void dispose() {
    _connectivitySubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshStatus());
    }
  }

  String _formatLastSync(String? value) {
    if (value == null) return AppLanguage.instance.translate('Never synced');
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return value;
    final local = parsed.toLocal();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour < 12 ? 'AM' : 'PM';
    return '${local.day} ${months[local.month - 1]} ${local.year}, '
        '$hour:$minute $period';
  }

  Future<void> _refreshStatus() async {
    final requestId = ++_statusRequest;
    final pending = await _repository.pendingSyncCount(
        ownerUserId: UserSession.currentUserId);
    final last = await _repository.lastSuccessfulSync(
        ownerUserId: UserSession.currentUserId);
    var backendAvailable = false;
    try {
      // The configured health endpoint is the source of truth. Network
      // interface and third-party ping checks can be blocked by browser CORS.
      backendAvailable =
          await (widget.backendCheck ?? SyncService.checkServer)();
    } catch (error) {
      debugPrint('[sync-status] backend health check failed: $error');
    }
    if (!mounted || requestId != _statusRequest) return;
    setState(() {
      _pendingRecords = pending;
      _isOnline = backendAvailable;
      _lastSync = _formatLastSync(last);
    });
  }

  Future<void> _syncNow() async {
    setState(() => _isSyncing = true);
    try {
      final summary = await SyncService.syncPending(retryFailed: true);
      if (!mounted) return;
      final message = summary.message ??
          (summary.synchronized > 0
              ? 'Synced ${summary.synchronized} record(s) with the server.'
              : summary.pending == 0
                  ? 'There are no pending records.'
                  : 'No records could be synced yet. They remain saved on this device.');
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLanguage.instance.translate(message))));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(AppLanguage.instance.translate(
                'Synchronization failed. Saved records remain queued.'))));
      }
    } finally {
      if (mounted) {
        setState(() => _isSyncing = false);
        await _refreshStatus();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    if (UserSession.isDoctor) {
      return Scaffold(
        appBar: AppBar(
          title: Text(AppLanguage.instance.translate('Settings')),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppMetrics.spaceL),
            child: Text(AppLanguage.instance.translate(
                'Synchronization is not available for Doctor accounts.')),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
          title: Text(AppLanguage.instance.translate('Data Synchronization'))),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppMetrics.spaceL),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppMetrics.spaceL),
                decoration: BoxDecoration(
                  color: _isOnline
                      ? AppColors.success.withValues(alpha: 0.10)
                      : AppColors.greyText.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(AppMetrics.cardRadius),
                  border: Border.all(
                    color: _isOnline
                        ? AppColors.success.withValues(alpha: 0.35)
                        : AppColors.greyText.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _isOnline
                          ? Icons.cloud_done_rounded
                          : Icons.cloud_off_rounded,
                      color: _isOnline ? AppColors.success : AppColors.greyText,
                      size: 32,
                    ),
                    const SizedBox(width: AppMetrics.spaceM),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(AppLanguage.instance.translate('Current Status'),
                              style: Theme.of(context).textTheme.bodyMedium,
                              softWrap: true),
                          Text(
                            AppLanguage.instance
                                .translate(_isOnline ? 'Online' : 'Offline'),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: _isOnline
                                  ? AppColors.success
                                  : AppColors.greyText,
                            ),
                            softWrap: true,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: AppLanguage.instance
                          .translate("Check server connection"),
                      onPressed: _refreshStatus,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppMetrics.spaceL),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppMetrics.spaceM),
                decoration: BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.circular(AppMetrics.cardRadius),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.08),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.lightPink,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.history_rounded,
                          color: AppColors.primary),
                    ),
                    const SizedBox(width: AppMetrics.spaceM),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(AppLanguage.instance.translate('Last Sync'),
                              style: Theme.of(context).textTheme.bodyMedium),
                          Text(_lastSync,
                              style: Theme.of(context).textTheme.titleMedium,
                              softWrap: true),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppMetrics.spaceM),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppMetrics.spaceM),
                decoration: BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.circular(AppMetrics.cardRadius),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.08),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: _pendingRecords > 0
                            ? AppColors.warning.withValues(alpha: 0.12)
                            : AppColors.success.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        Icons.pending_actions_rounded,
                        color: _pendingRecords > 0
                            ? AppColors.warning
                            : AppColors.success,
                      ),
                    ),
                    const SizedBox(width: AppMetrics.spaceM),
                    Expanded(
                      child: Text(
                        '${AppLanguage.instance.translate('Records waiting for synchronization')}: $_pendingRecords',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppMetrics.spaceXL),
              if (_isSyncing) ...[
                const LinearProgressIndicator(
                  color: AppColors.primary,
                  backgroundColor: AppColors.lightPink,
                ),
                const SizedBox(height: AppMetrics.spaceM),
              ],
              AppButton(
                label: AppLanguage.instance.translate('Sync Now'),
                icon: Icons.sync_rounded,
                isLoading: _isSyncing,
                onPressed: _pendingRecords > 0 ? _syncNow : null,
              ),
              const SizedBox(height: AppMetrics.spaceL),
            ],
          ),
        ),
      ),
    );
  }
}
