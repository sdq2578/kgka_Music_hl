import 'package:flutter/material.dart';
import '../design_tokens.dart';

import '../../controllers/auth_controller.dart';
import '../../models/music_models.dart';
import '../../services/music_api.dart';
import '../../services/membership_summary.dart';
import '../adaptive_layout.dart';
import '../widgets/toast.dart';

/// 我的 VIP 信息页。
class VipInfoPage extends StatefulWidget {
  const VipInfoPage({super.key, required this.api, required this.auth});

  final MusicApi api;
  final AuthController auth;

  @override
  State<VipInfoPage> createState() => _VipInfoPageState();
}

class _VipInfoPageState extends State<VipInfoPage> {
  UserVipInfo? _vip;
  VipReceiveHistory? _history;
  var _isLoading = true;
  var _isClaiming = false;
  String? _vipError;
  String? _historyError;
  int _generation = 0;
  LoginSession? _session;

  @override
  void initState() {
    super.initState();
    _session = widget.auth.session;
    widget.auth.addListener(_authChanged);
    _load();
  }

  void _authChanged() {
    if (identical(_session, widget.auth.session)) return;
    _session = widget.auth.session;
    _vip = null;
    _history = null;
    _load();
  }

  @override
  void dispose() {
    _generation++;
    widget.auth.removeListener(_authChanged);
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _isLoading = true;
      _vipError = null;
      _historyError = null;
    });
    bool current() => mounted && generation == _generation;
    if (!widget.auth.isLoggedIn) {
      setState(() {
        _vip = null;
        _history = null;
        _isLoading = false;
        _vipError = '请登录后查看会员权益';
      });
      return;
    }
    await Future.wait([
      () async {
        try {
          final vip = await widget.api.vipDetail().timeout(
            const Duration(seconds: 25),
          );
          if (current()) setState(() => _vip = vip);
        } catch (_) {
          if (current()) {
            setState(
              () => _vipError = '会员信息刷新失败${_vip == null ? '' : '，显示上次结果'}',
            );
          }
        }
      }(),
      () async {
        try {
          final history = await widget.api.vipReceiveHistory().timeout(
            const Duration(seconds: 25),
          );
          if (current()) setState(() => _history = history);
        } catch (_) {
          if (current()) setState(() => _historyError = '福利记录刷新失败，请重试');
        }
      }(),
    ]);
    if (current()) setState(() => _isLoading = false);
  }

  Future<void> _claimDailyVip() async {
    if (_isClaiming || !widget.auth.isLoggedIn) return;
    final session = widget.auth.session;
    setState(() => _isClaiming = true);
    try {
      final result = await widget.api.dailyVip();
      if (!mounted || !identical(session, widget.auth.session)) return;
      if (result.status == 1) {
        Toast.success('领取成功，快去体验 VIP 特权吧');
      } else {
        Toast.info('今日已领取或暂不可领取');
      }
      await _load();
    } catch (e) {
      if (mounted) Toast.error('领取失败：$e');
    } finally {
      if (mounted) setState(() => _isClaiming = false);
    }
  }

  /// 今天是否已领取过 VIP（含后台自动领取）。
  bool _isClaimedToday(VipReceiveHistory? history) {
    if (history == null) return false;
    final today = DateTime.now().toIso8601String().split('T').first;
    for (final item in history.items) {
      if (item.day == today && item.receiveVip == 1) return true;
    }
    return false;
  }

  int get _calendarYear {
    final month = _history?.month;
    if (month != null && month.length >= 7) {
      return int.tryParse(month.substring(0, 4)) ?? DateTime.now().year;
    }
    return DateTime.now().year;
  }

  int get _calendarMonth {
    final month = _history?.month;
    if (month != null && month.length >= 7) {
      return int.tryParse(month.substring(5, 7)) ?? DateTime.now().month;
    }
    return DateTime.now().month;
  }

  /// 本月已领取的日期（按日去重）。
  Set<int> get _claimedDays {
    final result = <int>{};
    final prefix =
        '$_calendarYear-${_calendarMonth.toString().padLeft(2, '0')}';
    for (final item in _history?.items ?? const <VipReceiveItem>[]) {
      if (item.receiveVip == 1 && (item.day?.startsWith(prefix) ?? false)) {
        final day = int.tryParse((item.day ?? '').split('-').last);
        if (day != null) result.add(day);
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('我的 VIP')),
      body: AdaptiveContentPadding(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    if (_vipError != null || _historyError != null)
                      TextButton(
                        onPressed: _load,
                        child: Text([?_vipError, ?_historyError].join('；')),
                      ),
                    _VipStatusCard(vip: _vip),
                    const SizedBox(height: 16),
                    _DailyVipCard(
                      isClaiming: _isClaiming,
                      claimedToday: _history == null || _historyError != null
                          ? null
                          : _isClaimedToday(_history),
                      onClaim: _claimDailyVip,
                    ),
                    if ((_vip?.busiVip.isNotEmpty ?? false)) ...[
                      const SizedBox(height: 24),
                      const _SectionTitle('会员类型与有效期'),
                      const SizedBox(height: 8),
                      ..._vip!.busiVip.map((info) => _BusiVipTile(info: info)),
                    ],
                    if ((_history?.items.isNotEmpty ?? false)) ...[
                      const SizedBox(height: 24),
                      const _SectionTitle('本月领取记录'),
                      const SizedBox(height: 4),
                      _VipCalendar(
                        year: _calendarYear,
                        month: _calendarMonth,
                        claimedDays: _claimedDays,
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}

/// VIP 状态卡片。
class _VipStatusCard extends StatelessWidget {
  const _VipStatusCard({required this.vip});

  final UserVipInfo? vip;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isVip = vip != null && hasMembership(vip!);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isVip
              ? const [Color(0xFFF7D774), Color(0xFFE8A33D), Color(0xFFB96A1F)]
              : [
                  colorScheme.surfaceContainerHighest,
                  colorScheme.surfaceContainer,
                ],
        ),
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Row(
        children: [
          Icon(
            Icons.workspace_premium_rounded,
            size: 44,
            color: isVip ? Colors.white : colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  vip == null
                      ? '会员状态待查询'
                      : isVip
                      ? '当前有会员权益'
                      : '未查询到有效会员权益',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w900,
                    color: isVip ? Colors.white : colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _statusText(isVip),
                  style: TextStyle(
                    fontSize: 13,
                    color: isVip
                        ? Colors.white.withValues(alpha: .92)
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _statusText(bool isVip) {
    if (vip == null) return '请刷新查询';
    final info = vip!;
    final lines = <String>[
      '${info.isSuperVip ? '酷狗超级 VIP' : '酷狗音乐 VIP'}：${membershipActive(info.isVipActive || info.isSuperVip, info.vipEndTime) ? '已开通' : '未开通或已到期'}',
      if (info.isVipActive || info.isSuperVip)
        membershipValidity(info.vipEndTime),
      if (info.isConceptVip &&
          !info.busiVip.any((b) => membershipName(b) == '酷狗概念版会员'))
        '酷狗概念版会员：已开通 · 有效期未提供',
      '各类权益单独计算，今日领取记录不代表全部 VIP 歌曲均可播放。',
    ];
    return lines.join('\n');
  }
}

/// 每日 VIP 领取卡片。
class _DailyVipCard extends StatelessWidget {
  const _DailyVipCard({
    required this.isClaiming,
    required this.claimedToday,
    required this.onClaim,
  });

  final bool isClaiming;
  final bool? claimedToday;
  final VoidCallback onClaim;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        children: [
          Icon(
            Icons.card_giftcard_rounded,
            color: colorScheme.primary,
            size: 32,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '每日 VIP 福利',
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  claimedToday == null
                      ? '今日领取状态未查询到'
                      : claimedToday!
                      ? '今日福利已领取，权益以平台返回为准'
                      : '今日记录中暂无领取成功记录',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(
            onPressed: isClaiming || claimedToday != false ? null : onClaim,
            child: isClaiming
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  )
                : Text(
                    claimedToday == null
                        ? '待查询'
                        : claimedToday!
                        ? '今日已领取'
                        : '领取',
                  ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: Theme.of(
        context,
      ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
    );
  }
}

/// 业务线 VIP 信息行。
class _BusiVipTile extends StatelessWidget {
  const _BusiVipTile({required this.info});

  final BusiVipInfo info;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(
            info.isVip ? Icons.verified_rounded : Icons.verified_outlined,
            color: info.isVip
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
            size: 22,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  membershipName(info),
                  style: Theme.of(
                    context,
                  ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  membershipValidity(info.vipEndTime),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Text(
            membershipActive(info.isVip, info.vipEndTime) ? '已开通' : '未开通或已到期',
            style: TextStyle(
              fontSize: 13,
              color: info.isVip
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// 本月领取记录日历，已领取日期高亮。
class _VipCalendar extends StatelessWidget {
  const _VipCalendar({
    required this.year,
    required this.month,
    required this.claimedDays,
  });

  final int year;
  final int month;
  final Set<int> claimedDays;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final firstWeekday = DateTime(year, month, 1).weekday;
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final leading = List<int>.filled(firstWeekday - 1, 0);
    final cells = <int>[
      ...leading,
      ...List.generate(daysInMonth, (i) => i + 1),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '$year 年 $month 月',
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 7,
            mainAxisSpacing: 4,
            children: [
              for (final label in const ['一', '二', '三', '四', '五', '六', '日'])
                Center(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              for (final day in cells)
                day == 0
                    ? const SizedBox.shrink()
                    : _CalendarDay(
                        day: day,
                        claimed: claimedDays.contains(day),
                      ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CalendarDay extends StatelessWidget {
  const _CalendarDay({required this.day, required this.claimed});

  final int day;
  final bool claimed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: claimed ? colorScheme.primary : null,
          shape: BoxShape.circle,
        ),
        child: Text(
          '$day',
          style: TextStyle(
            color: claimed ? colorScheme.onPrimary : colorScheme.onSurface,
            fontWeight: claimed ? FontWeight.w800 : FontWeight.w500,
            fontSize: 14,
          ),
        ),
      ),
    );
  }
}
