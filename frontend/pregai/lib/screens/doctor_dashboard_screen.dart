import 'package:flutter/material.dart';
import '../localization/app_language.dart';
import '../session/user_session.dart';
import '../theme/app_theme.dart';
import '../widgets/action_card.dart';
import '../widgets/bottom_navigation.dart';
import '../widgets/logout_helper.dart';
import 'reports_screen.dart';
import 'patient_assignment_requests_screen.dart';
import '../services/auth_api.dart';
import 'doctor_profile_screen.dart';

/// Doctor's dashboard — a tab-root screen reusing the same
/// PatientRecordsScreen/RiskAssessmentScreen/
/// SettingsScreen as the ASHA dashboard via the shared bottom nav
/// (see widgets/bottom_navigation.dart's handleTabTap), plus a direct
/// Reports quick action. No Doctor-only screens needed to be created
/// beyond this dashboard shell, since the underlying data screens are
/// already shared/generic.
class DoctorDashboardScreen extends StatefulWidget {
  const DoctorDashboardScreen({super.key});

  @override
  State<DoctorDashboardScreen> createState() => _DoctorDashboardScreenState();
}

class _DoctorDashboardScreenState extends State<DoctorDashboardScreen> {
  int? _pendingRequestCount;
  Map<String, dynamic>? _doctorProfile;

  @override
  void initState() {
    super.initState();
    _refreshRequestCount();
  }

  Future<void> _refreshRequestCount() async {
    try {
      final profile = await AuthApi.getMyDoctorProfile();
      if (mounted) setState(() => _doctorProfile = profile);
      if (!{'approved', 'legacy'}.contains(profile['approval_status']) || profile['is_active'] == false) return;
      final requests = await AuthApi.getPendingPatientAssignmentRequests();
      if (mounted) setState(() => _pendingRequestCount = requests.length);
    } on Exception {
      if (mounted) setState(() => _pendingRequestCount = null);
    }
  }

  Future<void> _openProfile() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DoctorProfileScreen()));
    await _refreshRequestCount();
  }

  Future<void> _openAssignmentRequests() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => const PatientAssignmentRequestsScreen(),
    ));
    await _refreshRequestCount();
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    final canUseClinicalFeatures =
        {'approved', 'legacy'}.contains(_doctorProfile?['approval_status']) &&
            _doctorProfile?['is_active'] != false;
    final actions = [
      if (canUseClinicalFeatures) _QuickAction(
        icon: Icons.folder_shared_outlined,
        title: AppLanguage.instance.translate("Patient Records"),
        subtitle: AppLanguage.instance.translate("Patients under your care"),
        onTap: () => Navigator.of(context).pushNamed('/patient-records'),
      ),
      if (canUseClinicalFeatures) _QuickAction(
        icon: Icons.assignment_ind_outlined,
        title: AppLanguage.instance.translate('Patient Assignment Requests'),
        subtitle: _pendingRequestCount == null
            ? AppLanguage.instance.translate('Tap to view requests')
            : '$_pendingRequestCount ${AppLanguage.instance.translate('pending requests')}',
        onTap: _openAssignmentRequests,
      ),
      if (canUseClinicalFeatures) _QuickAction(
        icon: Icons.health_and_safety_outlined,
        title: AppLanguage.instance.translate("Risk Assessment"),
        subtitle:
            AppLanguage.instance.translate("Vitals, labs, and risk status"),
        onTap: () => Navigator.of(context).pushNamed('/risk-assessment'),
      ),
      if (canUseClinicalFeatures) _QuickAction(
        icon: Icons.analytics_outlined,
        title: AppLanguage.instance.translate("Reports"),
        subtitle: AppLanguage.instance.translate("Clinical summaries"),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const ReportsScreen()),
        ),
      ),
      _QuickAction(
        icon: Icons.badge_outlined,
        title: 'Professional Profile',
        subtitle: _doctorProfile == null
            ? 'Complete your professional details'
            : '${_doctorProfile!['profile_completion'] ?? 0}% complete · ${_doctorProfile!['approval_status'] ?? 'pending'}',
        onTap: _openProfile,
      ),
    ];

    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _Header()),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                AppMetrics.spaceL,
                AppMetrics.spaceL,
                AppMetrics.spaceL,
                AppMetrics.spaceL,
              ),
              sliver: SliverToBoxAdapter(
                child: Text(AppLanguage.instance.translate('Quick Actions'),
                    style: Theme.of(context).textTheme.headlineMedium),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                AppMetrics.spaceL,
                0,
                AppMetrics.spaceL,
                AppMetrics.spaceL,
              ),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: AppMetrics.spaceM,
                  crossAxisSpacing: AppMetrics.spaceM,
                  childAspectRatio: 0.78,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final action = actions[index];
                    return ActionCard(
                      icon: action.icon,
                      title: action.title,
                      subtitle: action.subtitle,
                      onTap: action.onTap,
                    );
                  },
                  childCount: actions.length,
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: AppBottomNavigation(
        currentIndex: 0,
        onTap: (index) => handleTabTap(context, index, 0),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(
          AppMetrics.spaceL, AppMetrics.spaceL, AppMetrics.spaceL, 0),
      padding: const EdgeInsets.all(AppMetrics.spaceL),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.25),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppLanguage.instance.translate('Welcome, Doctor 👋'),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  AppLanguage.instance
                      .translate('Clinical Monitoring Dashboard'),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w500),
                ),
                if (UserSession.currentUserId.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    '${AppLanguage.instance.translate('Signed in as')}: ${UserSession.displayName}',
                    style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: AppLanguage.instance.translate("Log out"),
            onPressed: () => confirmLogout(context),
            icon: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  shape: BoxShape.circle),
              child: const Icon(Icons.logout_rounded,
                  color: Colors.white, size: 22),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickAction {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  _QuickAction(
      {required this.icon,
      required this.title,
      required this.subtitle,
      required this.onTap});
}
