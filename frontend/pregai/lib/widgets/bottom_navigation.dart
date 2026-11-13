import 'package:flutter/material.dart';
import '../session/user_session.dart';
import '../theme/app_theme.dart';
import '../localization/app_language.dart';

class AppBottomNavigation extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const AppBottomNavigation({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  static const _items = [
    _NavItem(icon: Icons.home_rounded, label: 'Home', routeIndex: 0),
    _NavItem(icon: Icons.people_alt_rounded, label: 'Patients', routeIndex: 1),
    _NavItem(
        icon: Icons.health_and_safety_rounded, label: 'Risk', routeIndex: 2),
    _NavItem(icon: Icons.settings_rounded, label: 'Settings', routeIndex: 3),
  ];

  @override
  Widget build(BuildContext context) {
    final visibleItems =
        UserSession.isPatient ? [_items[0], _items[3]] : _items;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.10),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 72,
          child: Row(
            children: visibleItems.map((item) {
              final selected = item.routeIndex == currentIndex;

              return Expanded(
                child: InkWell(
                  onTap: () => onTap(item.routeIndex),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(
                      vertical: 5,
                      horizontal: 3,
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    decoration: BoxDecoration(
                      color:
                          selected ? AppColors.lightPink : Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          item.icon,
                          color:
                              selected ? AppColors.primary : AppColors.greyText,
                          size: 22,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          AppLanguage.instance.translate(item.label),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                            color: selected
                                ? AppColors.primary
                                : AppColors.greyText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}

class _NavItem {
  final IconData icon;
  final String label;
  final int routeIndex;

  const _NavItem({
    required this.icon,
    required this.label,
    required this.routeIndex,
  });
}

void handleTabTap(
  BuildContext context,
  int index,
  int currentIndex,
) {
  if (index == currentIndex) return;

  final routes = UserSession.isPatient
      ? {0: '/patient-home', 3: '/settings'}
      : {
          0: UserSession.isDoctor ? '/doctor-home' : '/home',
          1: '/patient-records',
          2: '/risk-assessment',
          3: '/settings',
        };

  final route = routes[index];

  if (route == null) return;

  Navigator.of(context).pushReplacementNamed(route);
}
