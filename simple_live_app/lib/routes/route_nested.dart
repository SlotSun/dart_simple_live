import 'package:get/get_core/src/get_main.dart';
import 'package:get/get_navigation/src/extension_navigation.dart';
import 'package:get/get_navigation/src/routes/default_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/routes/app_pages.dart';

class RouteNested extends StatelessWidget {
  final dynamic id;
  final Widget child;
  const RouteNested({super.key, this.id, required this.child});

  @override
  Widget build(BuildContext context) {
    return Navigator(
      key: Get.nestedKey(id),
      onGenerateInitialRoutes: (_, __) => [
        MaterialPageRoute(builder: (_) => child),
      ],
      onGenerateRoute: (settings) {
        Get.routing.args = settings.arguments;
        final name = settings.name!.split('?')[0];
        final page = AppPages.routes.firstWhere((p) => name == p.name);
        Get.parameters = Get.routeTree.matchRoute(settings.name!).parameters;
        return GetPageRoute(
          settings: settings,
          page: page.page,
          binding: page.binding,
          bindings: page.bindings,
        );
      },
    );
  }
}
