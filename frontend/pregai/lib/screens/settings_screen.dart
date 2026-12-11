import 'package:flutter/material.dart';

import '../session/user_session.dart';
import '../data/patient_repository.dart';
import '../services/auth_api.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_navigation.dart';
import '../widgets/logout_helper.dart';
import '../widgets/section_header.dart';
import '../localization/app_language.dart';
import 'sync_screen.dart';
import 'profile_screen.dart';
import 'backup_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _notificationsEnabled = true;
  Map<String, dynamic>? _patientProfile;
  bool _patientProfileLoading = false;
  bool _patientProfileUnavailable = false;

  String get _language => AppLanguage.instance.language;

  String _t(String text) {
    return AppLanguage.instance.translate(text);
  }

  @override
  void initState() {
    super.initState();
    if (UserSession.isPatient) _loadPatientProfile();
  }

  Future<void> _loadPatientProfile() async {
    setState(() {
      _patientProfileLoading = true;
      _patientProfileUnavailable = false;
    });
    Map<String, dynamic>? patient;
    try {
      patient = await AuthApi.getMyPatient();
    } on AuthApiException {
      // The same account-scoped offline record fallback is used by the dashboard.
    }
    if (patient == null) {
      try {
        final repository = PatientRepository();
        Map<String, Object?>? local;
        final id = UserSession.currentPatientId;
        if (id != null) {
          local = await repository.getRegistration(id,
              ownerUserId: UserSession.currentUserId);
        }
        local ??= await repository.getRegistrationByEmail(
            UserSession.currentUserEmail,
            ownerUserId: UserSession.currentUserId);
        if (local != null) patient = Map<String, dynamic>.from(local);
      } on Object {
        // Offline profile storage may not be available on every platform.
      }
    }
    if (!mounted) return;
    setState(() {
      _patientProfile = patient;
      _patientProfileUnavailable = patient == null;
      _patientProfileLoading = false;
    });
  }

  Future<void> _pickLanguage() async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Container(
        padding: const EdgeInsets.all(AppMetrics.spaceL),
        decoration: const BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(24),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _t('Select Language'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: AppMetrics.spaceM),
            for (final lang in ['English', 'Hindi'])
              Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(lang == 'Hindi' ? 'हिन्दी' : 'English'),
                  trailing: _language == lang
                      ? const Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.primary,
                        )
                      : null,
                  onTap: () async {
                    await AppLanguage.instance.setLanguage(lang);

                    if (sheetContext.mounted) {
                      Navigator.of(sheetContext).pop();
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _showInfoDialog(String title, String message) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        title: Text(_t(title)),
        content: Text(_t(message)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(
              _t('Close'),
              style: const TextStyle(
                color: AppColors.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _confirmLogout() => confirmLogout(context);

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(_t('Settings')),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppMetrics.spaceL),
          children: [
            if (UserSession.isPatient) ...[
              SectionHeader(
                title: _t('My Profile'),
                icon: Icons.person_outline,
              ),
              _SettingsCard(children: [
                if (_patientProfileLoading)
                  const Padding(
                    padding: EdgeInsets.all(AppMetrics.spaceM),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_patientProfile != null) ...[
                  _profileValue(
                      _t('Full Name'),
                      _patientProfile!['name'] ??
                          _patientProfile!['full_name']),
                  _profileValue(_t('Age'), _patientProfile!['age']),
                  _profileValue(_t('Phone Number'), _patientProfile!['phone']),
                  _profileValue(_t('Address'), _patientProfile!['address']),
                  if ((_patientProfile!['email'] ??
                          UserSession.currentUserEmail)
                      .toString()
                      .trim()
                      .isNotEmpty)
                    _profileValue(
                        _t('Email'),
                        _patientProfile!['email'] ??
                            UserSession.currentUserEmail),
                ] else
                  ListTile(
                    title: Text(_t(_patientProfileUnavailable
                        ? 'Profile information is unavailable.'
                        : 'Loading profile information...')),
                    trailing: IconButton(
                      tooltip: _t('Refresh'),
                      onPressed: _loadPatientProfile,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ),
              ]),
              const SizedBox(height: AppMetrics.spaceL),
            ],
            SectionHeader(
              title: _t('Account'),
              icon: Icons.account_circle_outlined,
            ),
            _SettingsCard(children: [
              _SettingsTile(
                icon: Icons.person_outline,
                title: UserSession.displayName.isNotEmpty
                    ? UserSession.displayName
                    : _t('Profile'),
                subtitle: UserSession.currentRole != null
                    ? _t(UserSession.currentRole!.label)
                    : _t('Account details'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ProfileScreen()),
                ),
              ),
            ]),
            const SizedBox(height: AppMetrics.spaceL),
            SectionHeader(
              title: _t('Preferences'),
              icon: Icons.tune_outlined,
            ),
            _SettingsCard(children: [
              _SettingsTile(
                icon: Icons.language_outlined,
                title: _t('Language'),
                subtitle: _t(_language),
                onTap: _pickLanguage,
              ),
              _SwitchTile(
                icon: Icons.notifications_outlined,
                title: _t('Notifications'),
                subtitle: _t('Reminders for ANC visits and follow-ups'),
                value: _notificationsEnabled,
                onChanged: (v) {
                  setState(() {
                    _notificationsEnabled = v;
                  });
                },
              ),
            ]),
            const SizedBox(height: AppMetrics.spaceL),
            SectionHeader(
              title: _t('Data'),
              icon: Icons.storage_outlined,
            ),
            _SettingsCard(children: [
              if (UserSession.isPatient || UserSession.isAshaWorker)
                _SettingsTile(
                  icon: Icons.sync_rounded,
                  title: _t('Data Synchronization'),
                  subtitle: _t('Manage offline & online sync'),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const SyncScreen(),
                    ),
                  ),
                ),
              _SettingsTile(
                icon: Icons.backup_outlined,
                title: _t('Backup'),
                subtitle: _t('Backup patient data locally'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const BackupScreen()),
                ),
              ),
            ]),
            const SizedBox(height: AppMetrics.spaceL),
            SectionHeader(
              title: _t('Privacy'),
              icon: Icons.privacy_tip_outlined,
            ),
            _SettingsCard(children: [
              _SettingsTile(
                icon: Icons.shield_outlined,
                title: _t('Privacy Information'),
                subtitle: _t('How patient data is handled'),
                onTap: () => _showInfoDialog(
                  'Privacy Information',
                  'Account email and password are sent to the configured PregAI backend for verification and login. Deploy the app and backend over HTTPS. Patient records continue to use the existing local/offline record flow; cloud storage depends on the configured backend database.',
                ),
              ),
            ]),
            const SizedBox(height: AppMetrics.spaceL),
            SectionHeader(
              title: _t('About'),
              icon: Icons.info_outline_rounded,
            ),
            _SettingsCard(children: [
              _SettingsTile(
                icon: Icons.favorite_border_rounded,
                title: _t('About PregAI'),
                subtitle: _t('Maternal Care Assistant'),
                onTap: () => _showInfoDialog(
                  'About PregAI',
                  'PregAI is a maternal healthcare assistant concept, designed to support health workers with patient registration, ANC tracking, and risk awareness.',
                ),
              ),
              _SettingsTile(
                icon: Icons.tag_outlined,
                title: _t('Version'),
                subtitle:
                    AppLanguage.instance.translate("1.0.0 (Frontend Demo)"),
              ),
            ]),
            const SizedBox(height: AppMetrics.spaceL),
            SectionHeader(
              title: _t('Session'),
              icon: Icons.logout_rounded,
            ),
            _SettingsCard(children: [
              _SettingsTile(
                icon: Icons.logout_rounded,
                title: _t('Log Out'),
                subtitle: _t('End this session and return to Sign In'),
                onTap: _confirmLogout,
              ),
            ]),
            const SizedBox(height: AppMetrics.spaceL),
          ],
        ),
      ),
      bottomNavigationBar: AppBottomNavigation(
        currentIndex: 3,
        onTap: (index) => handleTabTap(context, index, 3),
      ),
    );
  }

  Widget _profileValue(String label, dynamic value) {
    final text = value?.toString().trim() ?? '';
    return ListTile(
      dense: true,
      title: Text(label),
      subtitle: Text(text.isEmpty ? _t('Not recorded') : text),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  final List<Widget> children;

  const _SettingsCard({
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(
          AppMetrics.cardRadius,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppMetrics.cardRadius),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (int i = 0; i < children.length; i++) ...[
              children[i],
              if (i != children.length - 1)
                const Divider(
                  height: 1,
                  indent: 56,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return ListTile(
      onTap: onTap,
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppColors.lightPink,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          icon,
          color: AppColors.primary,
          size: 20,
        ),
      ),
      title: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      subtitle: Text(
        subtitle,
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      trailing: onTap != null
          ? const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.greyText,
            )
          : null,
    );
  }
}

class _SwitchTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SwitchTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppColors.lightPink,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          icon,
          color: AppColors.primary,
          size: 20,
        ),
      ),
      title: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      subtitle: Text(
        subtitle,
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      trailing: Switch(
        value: value,
        activeThumbColor: AppColors.primary,
        onChanged: onChanged,
      ),
    );
  }
}
