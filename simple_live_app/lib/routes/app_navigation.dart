import 'dart:io';

import 'package:get/get.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_app/models/db/follow_user.dart';
import 'package:simple_live_app/models/sync_client_info_model.dart';
import 'package:simple_live_app/modules/indexed/indexed_controller.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/sync_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

/// APP页面跳转封装
/// * 所有页面跳转都应该使用此类
class AppNavigator {
  /// 中继，用于适配横向桌面panel
  static Future<T?> _go<T>(
    String name, {
    dynamic arguments,
    Map<String, String>? parameters,
  }) async {
    final isLandscape = Get.context?.isLandscape ?? false;
    if (isLandscape) {
      // 当前 Tab 的稳定 index（items[i].index）
      final tabId = Get.find<IndexedController>().index.value;
      return Get.toNamed<T>(name, id: tabId, arguments: arguments, parameters: parameters);
    } else {
      return Get.toNamed<T>(name, arguments: arguments, parameters: parameters);
    }
  }

  /// home
  /// 搜索
  static void toSearch() {
    _go(RoutePath.kSearch);
  }

  /// 跳转至分类详情
  static void toCategoryDetail({required Site site, required LiveSubCategory category}) {
    _go(RoutePath.kCategoryDetail, arguments: [site, category]);
  }

  /// 跳转至二维码登录
  static Future toQRCoreLogin({required Account account}) async {
    _go(RoutePath.kAccountQRLogin, arguments: account);
  }

  /// 跳转至哔哩哔哩网页登录
  static Future toBiliBiliWebLogin({required Account account}) async {
    _go(RoutePath.kBiliBiliWebLogin, arguments: account);
  }

  /// 跳转至哔哩哔哩登录
  static Future toBiliBiliLogin() async {
    if (Platform.isAndroid || Platform.isIOS) {
      await _go(RoutePath.kBiliBiliWebLogin);
    } else {
      await _go(RoutePath.kBiliBiliQRLogin);
    }
  }

  /// 跳转至同步设备
  static Future toSyncDevice(SyncClinet client, SyncClientInfoModel info) async {
    await _go(
      RoutePath.kLocalSyncDevice,
      arguments: {
        "client": client,
        "info": info,
      },
    );
  }

  /// 跳转至关注设置
  static void toFollowSetting() {
    _go(RoutePath.kSettingsFollow);
  }

  /// 跳转至我的关注
  static void toFollowUser() {
    _go(RoutePath.kFollowUser);
  }

  /// 跳转至关注用户信息详情
  static void toFollowInfo(FollowUser follow) {
    _go(RoutePath.kFollowInfo, arguments: follow);
  }

  /// 跳转至直播间
  static void toLiveRoomDetail({required Site site, required String roomId}) async {
    // 不再提示
    Get.toNamed(RoutePath.kLiveRoomDetail, arguments: site, parameters: {
      "roomId": roomId,
    });
  }

  /// mine
  /// 观看记录
  static void toHistory(){
    _go(RoutePath.kHistory);
  }

  /// 跳转至账号管理
  static void toSettingsAccount(){
    _go(RoutePath.kSettingsAccount);
  }

  /// 跳转至数据同步
  static void toDataSync(){
    _go(RoutePath.kSync);
  }

  /// 跳转至工具箱
  static void toTools() {
    _go(RoutePath.kTools);
  }

  /// 跳转至外观设置
  static void toAppstyleSetting() {
    _go(RoutePath.kAppstyleSetting);
  }

  /// 跳转至主页设置
  static void toSettingsIndexed() {
    _go(RoutePath.kSettingsIndexed);
  }

  /// 跳转至直播间设置
  static void toSettingsPlay() {
    _go(RoutePath.kSettingsPlay);
  }

  /// 跳转至弹幕设置
  static void toSettingsDanmu() {
    _go(RoutePath.kSettingsDanmu);
  }

  /// 跳转至定时关闭设置
  static void toSettingsAutoExit() {
    _go(RoutePath.kSettingsAutoExit);
  }

  /// 跳转至其他设置
  static void toSettingsOther() {
    _go(RoutePath.kSettingsOther);
  }

  /// 跳转至安全设置
  static void toSettingsSafe() {
    _go(RoutePath.kSettingsSafe);
  }

  /// 跳转至弹幕关键词屏蔽
  static void toSettingsDanmuShield() {
    _go(RoutePath.kSettingsDanmuShield);
  }

  /// 扫描二维码（同步）
  /// * 返回扫码结果（房间号/局域网地址），取消时返回 null
  static Future<String?> toSyncScan() {
    return _go<String>(RoutePath.kSyncScan);
  }

  /// 跳转至局域网同步
  /// * [roomId] 扫码得到的房间号，为空时进入创建/加入页面
  static Future<void> toLocalSync({String? roomId}) {
    return _go(RoutePath.kLocalSync, arguments: roomId);
  }

  /// 跳转至远程同步-房间
  /// * [roomId] 为 5 位房间号
  static Future<void> toRemoteSyncRoom({String? roomId}) {
    return _go(RoutePath.kRemoteSyncRoom, arguments: roomId);
  }

  /// 跳转至远程同步-WebDAV
  static Future<void> toRemoteSyncWebDav() {
    return _go(RoutePath.kRemoteSyncWebDav);
  }

  /// 跳转至远程同步-WebDAV配置
  static Future<void> toRemoteSyncWebDavConfig() {
    return _go(RoutePath.kRemoteSyncWebDavConfig);
  }

}
