import 'dart:io';

import 'package:get/get.dart';
import 'package:window_manager/window_manager.dart';

class WindowHeaderController extends GetxController {
  static WindowHeaderController get instance => Get.find<WindowHeaderController>();
  Window get curWindow => WindowManager.instance.getCurrent()!;

  /// 当前窗口是否处于最大化状态
  final isMaximized = false.obs;
  var height = 32.0.obs;
  final bool _isWindows = Platform.isWindows;

  @override
  void onInit() {
    super.onInit();
    curWindow.addListener(
      (event) async {
        switch (event) {
          case WindowResizedEvent():
            syncMaximizedState();
            break;
          default:
            break;
        }
      },
    );
    syncMaximizedState();
  }

  void hideHeader() {
    if (_isWindows) {
      height.value = 0;
    } else {
      curWindow.titleBarStyle = TitleBarStyle.hidden;
    }
  }

  void showHeader() {
    if (_isWindows) {
      height.value = 32.0;
    } else {
      curWindow.titleBarStyle = TitleBarStyle.normal;
    }
  }

  void syncMaximizedState() {
    try {
      if (isMaximized.value != curWindow.isMaximized) {
        isMaximized.value = curWindow.isMaximized;
      }
    } catch (_) {}
  }

  void minimize() {
    curWindow.minimize();
  }

  void maximize() {
    curWindow.maximize();
    isMaximized.value = true;
  }

  void unmaximize() {
    curWindow.unmaximize();
    isMaximized.value = false;
  }

  void toggleMaximize() {
    if (isMaximized.value) {
      unmaximize();
    } else {
      maximize();
    }
  }

  void close() {
    curWindow.close();
  }
}
