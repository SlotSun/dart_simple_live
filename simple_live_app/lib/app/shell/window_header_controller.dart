import 'dart:io';

import 'package:get/get.dart';
import 'package:window_manager/window_manager.dart';

class WindowHeaderController extends GetxController with WindowListener {
  static WindowHeaderController get instance => Get.find<WindowHeaderController>();

  /// 当前窗口是否处于最大化状态
  final isMaximized = false.obs;
  var height = 32.0.obs;
  final bool _isWindows = Platform.isWindows;

  @override
  void onInit() {
    super.onInit();

    windowManager.addListener(this);
    syncMaximizedState();
  }

  @override
  void onClose() {
    windowManager.removeListener(this);
    super.onClose();
  }

  void hideHeader() {
    if(_isWindows){
      height.value = 0;
    } else {
      windowManager.setTitleBarStyle(TitleBarStyle.hidden);
    }
    
  }

  void showHeader() {
    if (_isWindows) {
      height.value = 32.0;
    } else {
      windowManager.setTitleBarStyle(TitleBarStyle.normal);
    }
  }

  Future<void> syncMaximizedState() async {
    try {
      isMaximized.value = await windowManager.isMaximized();
    } catch (_) {}
  }

  Future<void> minimize() async {
    await windowManager.minimize();
  }

  Future<void> maximize() async {
    await windowManager.maximize();
  }

  Future<void> unmaximize() async {
    await windowManager.unmaximize();
  }

  Future<void> toggleMaximize() async {
    if (isMaximized.value) {
      await unmaximize();
    } else {
      await maximize();
    }
  }

  Future<void> close() async {
    await windowManager.close();
  }

  @override
  void onWindowMaximize() {
    isMaximized.value = true;
  }

  @override
  void onWindowUnmaximize() {
    isMaximized.value = false;
  }
}
