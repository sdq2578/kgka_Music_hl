import '../models/music_models.dart';

DateTime? membershipExpiry(String? raw) {
  final value = raw?.trim();
  if (value == null || value.isEmpty || value == '0') return null;
  final timestamp = int.tryParse(value);
  if (timestamp != null && timestamp > 100000000) {
    return DateTime.fromMillisecondsSinceEpoch(
      timestamp < 100000000000 ? timestamp * 1000 : timestamp,
    );
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null || parsed.year < 1970) return null;
  // Date-only expiry is inclusive through the end of that day.
  return value.length == 10
      ? parsed.add(const Duration(days: 1)).subtract(const Duration(seconds: 1))
      : parsed;
}

String membershipName(BusiVipInfo info) => switch (info.busiType
    ?.toLowerCase()) {
  'concept' || 'concept_vip' || 'youth' => '酷狗概念版会员',
  'music' || 'vip' => '酷狗音乐会员',
  _ => '专项会员权益${info.busiType?.isNotEmpty == true ? '（${info.busiType}）' : ''}',
};

String membershipValidity(String? raw) {
  final date = membershipExpiry(raw);
  return date == null
      ? '有效期：平台未提供'
      : '有效期至 ${date.toLocal().toString().split('.').first}';
}

bool membershipActive(bool flag, String? expiry, {DateTime? now}) {
  final end = membershipExpiry(expiry);
  return flag && (end == null || end.isAfter(now ?? DateTime.now()));
}

bool hasMembership(UserVipInfo info) =>
    membershipActive(info.isVipActive || info.isSuperVip, info.vipEndTime) ||
    (info.isConceptVip &&
        !info.busiVip.any((b) => membershipName(b) == '酷狗概念版会员')) ||
    info.busiVip.any((b) => membershipActive(b.isVip, b.vipEndTime));
