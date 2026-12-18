import 'dart:convert';

import '../../../common/common_asT.dart';

class DouyinUserInfoModel {
  DouyinUserInfoModel({
    this.id,
    this.nickname,
    this.shortId,
    this.sign,
    this.birthday,
    this.gender,
    this.avatar,
    this.sec_uid,
  });

  factory DouyinUserInfoModel.fromJson(Map<String, dynamic> json) => DouyinUserInfoModel(
        id: asT<String?>(json['id_str']),
        nickname: asT<String?>(json['nickname']),
        shortId: asT<String?>(json['short_id']),
        sign: asT<String?>(json['sign']),
        birthday: asT<String?>(json['birthday']),
        gender: asT<String?>(json['gender']),
        avatar: asT<String?>(json['avatar_thumb']['url_list'][0]),
        sec_uid: asT<String?>(json['sec_uid']),
      );

  String? id;
  String? nickname;
  String? shortId;
  String? sign;
  String? birthday;
  String? gender;
  String? avatar;
  // ignore: non_constant_identifier_names
  String? sec_uid;

  @override
  String toString() {
    return jsonEncode(this);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'nickname': nickname,
        'short_id': shortId,
        'sign': sign,
        'birthday': birthday,
        'gender': gender,
        'avatar': avatar,
        'sec_uid': sec_uid,
      };
}
