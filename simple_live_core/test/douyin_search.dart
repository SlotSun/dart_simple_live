import 'dart:convert';
import 'dart:io';

import 'package:simple_live_core/simple_live_core.dart';
import 'package:simple_live_core/src/platforms/douyin/douyin_utils.dart';
import 'package:test/test.dart';


void testDouyin() async{
  test('test_douyin_search',() async {
    LiveSite site = DouyinSite();
    var file = File('test/douyin_cookie.json');
    var cookieStr = await file.readAsString();
    site.setSiteAttrs(cookieStr);
    var res = await site.searchRooms('三角洲');
    print(res.items.length);
  });
  
  test('test_douyin_webid', () async {
    var res = await DouyinUtils.getWebId();
    print(res??'null');
  });
}


void main(){
  testDouyin();
}