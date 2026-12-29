import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/shell/window_header_controller.dart';
import 'package:window_manager/window_manager.dart';

class WindowHeaderCustom extends GetView<WindowHeaderController> {
  final Widget child;

  const WindowHeaderCustom({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    return Obx(
      () => windowHeaderLayout(
        height: controller.height.value,
        header: windowHeaderActions(context),
        child: child,
      ),
    );
  }

  // 标题栏按钮
  Widget windowHeaderActions(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    // 1 浏览器 tab 控件空间
    // 2 固定的 三个按钮 min&max&close
    return Material(
      color: Get.theme.appBarTheme.backgroundColor,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: Get.theme.dividerColor,
              width: 0.3,
            ),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanStart: (_) => controller.curWindow.startDragging(),
                onDoubleTap: controller.toggleMaximize,
                child: const SizedBox.expand(),
              ),
            ),
            WindowCaptionButton.minimize(
              brightness: brightness,
              onPressed: controller.minimize,
            ),
            Obx(
              () => controller.isMaximized.value
                  ? WindowCaptionButton.unmaximize(
                      brightness: brightness,
                      onPressed: controller.toggleMaximize,
                    )
                  : WindowCaptionButton.maximize(
                      brightness: brightness,
                      onPressed: controller.toggleMaximize,
                    ),
            ),
            WindowCaptionButton.close(
              brightness: brightness,
              onPressed: controller.close,
            ),
          ],
        ),
      ),
    );
  }

  Widget windowHeaderLayout({
    required double height,
    required Widget header,
    required Widget child,
  }) {
    return Overlay.wrap(
      child: Stack(
        children: [
          Column(
            children: [
              SizedBox(height: height),
              Expanded(child: child),
            ],
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: height,
            child: header,
          ),
        ],
      ),
    );
  }
}
