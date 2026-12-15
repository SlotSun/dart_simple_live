class BilibiliUserFollowStateModel {
  final int roomid;
  final int uid;
  final String uname;
  final String title;
  final String face;
  final int liveStatus;
  final int recordNum;
  final String recentRecordId;
  final int isAttention;
  final int clipnum;
  final int fansNum;
  final String areaName;
  final String areaValue;
  final String tags;
  final String recentRecordIdV2;
  final int recordNumV2;
  final int recordLiveTime;
  final String areaNameV2;
  final String roomNews;
  final bool switch_;
  final String watchIcon;
  final String textSmall;
  final String roomCover;
  final int parentAreaId;
  final int areaId;

  const BilibiliUserFollowStateModel({
    required this.roomid,
    required this.uid,
    required this.uname,
    required this.title,
    required this.face,
    required this.liveStatus,
    required this.recordNum,
    required this.recentRecordId,
    required this.isAttention,
    required this.clipnum,
    required this.fansNum,
    required this.areaName,
    required this.areaValue,
    required this.tags,
    required this.recentRecordIdV2,
    required this.recordNumV2,
    required this.recordLiveTime,
    required this.areaNameV2,
    required this.roomNews,
    required this.switch_,
    required this.watchIcon,
    required this.textSmall,
    required this.roomCover,
    required this.parentAreaId,
    required this.areaId,
  });

  factory BilibiliUserFollowStateModel.fromJson(Map<String, dynamic> json) {
    return BilibiliUserFollowStateModel(
      roomid: _toInt(json['roomid']),
      uid: _toInt(json['uid']),
      uname: json['uname']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      face: json['face']?.toString() ?? '',
      liveStatus: _toInt(json['live_status']),
      recordNum: _toInt(json['record_num']),
      recentRecordId: json['recent_record_id']?.toString() ?? '',
      isAttention: _toInt(json['is_attention']),
      clipnum: _toInt(json['clipnum']),
      fansNum: _toInt(json['fans_num']),
      areaName: json['area_name']?.toString() ?? '',
      areaValue: json['area_value']?.toString() ?? '',
      tags: json['tags']?.toString() ?? '',
      recentRecordIdV2: json['recent_record_id_v2']?.toString() ?? '',
      recordNumV2: _toInt(json['record_num_v2']),
      recordLiveTime: _toInt(json['record_live_time']),
      areaNameV2: json['area_name_v2']?.toString() ?? '',
      roomNews: json['room_news']?.toString() ?? '',
      switch_: json['switch'] == true,
      watchIcon: json['watch_icon']?.toString() ?? '',
      textSmall: json['text_small']?.toString() ?? '',
      roomCover: json['room_cover']?.toString() ?? '',
      parentAreaId: _toInt(json['parent_area_id']),
      areaId: _toInt(json['area_id']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'roomid': roomid,
      'uid': uid,
      'uname': uname,
      'title': title,
      'face': face,
      'live_status': liveStatus,
      'record_num': recordNum,
      'recent_record_id': recentRecordId,
      'is_attention': isAttention,
      'clipnum': clipnum,
      'fans_num': fansNum,
      'area_name': areaName,
      'area_value': areaValue,
      'tags': tags,
      'recent_record_id_v2': recentRecordIdV2,
      'record_num_v2': recordNumV2,
      'record_live_time': recordLiveTime,
      'area_name_v2': areaNameV2,
      'room_news': roomNews,
      'switch': switch_,
      'watch_icon': watchIcon,
      'text_small': textSmall,
      'room_cover': roomCover,
      'parent_area_id': parentAreaId,
      'area_id': areaId,
    };
  }

  static int _toInt(dynamic value, {int fallback = 0}) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim()) ?? fallback;
    return fallback;
  }
}