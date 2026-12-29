import 'package:material_ui/material_ui.dart';

import '../../../app/app_routes.dart';
import '../../../core/navigation/app_root_navigation.dart';
import '../../../core/widgets/navigation/role_dock.dart';

class OtkDock extends StatelessWidget {
  const OtkDock({super.key, this.profile = false});

  final bool profile;

  @override
  Widget build(BuildContext context) => RoleDock(
        showChat: false,
        selectionVisible: true,
        selectedIndex: profile ? 1 : 0,
        destinations: [
          RoleDockDestination(
            id: 'otk-home',
            label: 'OTK',
            icon: Icons.fact_check_outlined,
            selectedIcon: Icons.fact_check_rounded,
            active: !profile,
            routeName: AppRoutes.otkHome,
            onTap: () {
              if (profile) {
                AppRootNavigation.replaceRootRoute(context, AppRoutes.otkHome);
              }
            },
          ),
          RoleDockDestination(
            id: 'otk-profile',
            label: 'Profil',
            icon: Icons.person_outline,
            selectedIcon: Icons.person,
            active: profile,
            routeName: AppRoutes.profile,
            onTap: () {
              if (!profile) {
                AppRootNavigation.replaceRootRoute(context, AppRoutes.profile);
              }
            },
          ),
        ],
      );
}
