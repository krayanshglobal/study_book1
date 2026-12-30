import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/api/api_endpoints.dart';
import '../../../core/api/dio_client.dart';
import '../../../core/models/notification_model.dart';
import '../../../core/models/promo_model.dart';
import '../../../core/theme/app_colors.dart';
import '../../auth/providers/auth_provider.dart';
import '../../common/providers/notification_provider.dart';
import '../../common/widgets/app_drawer.dart';
import '../../common/widgets/shared_widgets.dart';

String _formatPointValue(num points) => points % 1 == 0
    ? points.toInt().toString()
    : points.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');

String _fmtPromoCountdown(Duration d) {
  if (d.isNegative || d.inSeconds <= 0) return 'Expired';
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  return '${h}h : ${m.toString().padLeft(2, '0')}m : ${s.toString().padLeft(2, '0')}s';
}

DateTime? _parseTestTime(Map t, String field) {
  try {
    final isEnd = field == 'end_time';
    final date = (isEnd ? t['end_date'] : t['start_date']) as String? ??
        t['scheduled_date'] as String;
    final time = t[field] as String;
    // Test date/time fields are entered and stored as IST wall-clock values.
    return DateTime.parse('${date}T$time:00+05:30');
  } catch (_) {
    return null;
  }
}

DateTime _inIst(DateTime value) =>
    value.toUtc().add(const Duration(hours: 5, minutes: 30));

String _fmtDate(DateTime dt) {
  final now = _inIst(DateTime.now());
  final ist = _inIst(dt);
  final diff = DateTime(ist.year, ist.month, ist.day)
      .difference(DateTime(now.year, now.month, now.day))
      .inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  const months = [
    '',
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec'
  ];
  return '${ist.day} ${months[ist.month]}';
}

String _fmtTime(DateTime dt) {
  final ist = _inIst(dt);
  final h = ist.hour % 12 == 0 ? 12 : ist.hour % 12;
  final m = ist.minute.toString().padLeft(2, '0');
  final ampm = ist.hour < 12 ? 'AM' : 'PM';
  return '$h:$m $ampm IST';
}

// ─────────────────────────────────────────────────────────────────────────────
class StudentDashboardScreen extends ConsumerStatefulWidget {
  const StudentDashboardScreen({super.key});

  @override
  ConsumerState<StudentDashboardScreen> createState() => _State();
}

class _State extends ConsumerState<StudentDashboardScreen> {
  List _upcoming = [];
  Map? _refs;
  List _announcements = [];
  Map<String, dynamic>? _dedication;
  List<PromoModel> _promos = [];
  int _activePromoIndex = 0;
  Map<String, String> _promoTimes = {};
  // Render the cached profile and page shell immediately. Network-backed
  // cards fill in independently instead of holding the entire dashboard.
  bool _loading = false;
  Timer? _promoTimer;
  Timer? _promoSlideTimer;
  bool _showContestInline = false;

  @override
  void initState() {
    super.initState();
    // Silently refresh user profile so that premium badges and quick-access
    // cards on the dashboard always show the current subscription state.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(ref.read(authProvider.notifier).refreshSilently());
      unawaited(_load());
    });
  }

  @override
  void dispose() {
    _promoTimer?.cancel();
    _promoSlideTimer?.cancel();
    super.dispose();
  }

  void _startPromoTimer() {
    _promoTimer?.cancel();
    if (_promos.isEmpty) return;
    _promoTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final updated = <String, String>{};
      for (final p in _promos) {
        updated[p.id] = _fmtPromoCountdown(p.remainingTime());
      }
      setState(() => _promoTimes = updated);
    });
  }

  void _startPromoAutoSlide() {
    _promoSlideTimer?.cancel();
    if (_promos.length <= 1) return;
    _promoSlideTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || _promos.length <= 1) return;
      setState(
          () => _activePromoIndex = (_activePromoIndex + 1) % _promos.length);
    });
  }

  Future<void> _load() async {
    List upcoming = [];
    Map? referrals;
    List announcements = [];
    Map<String, dynamic>? dedication;
    List<PromoModel> promos = [];

    Future<dynamic> safeGet(
      String endpoint, {
      Map<String, dynamic>? queryParameters,
    }) async {
      try {
        final response = await dioClient.get(
          endpoint,
          queryParameters: queryParameters,
        );
        return response.data;
      } catch (_) {
        return null;
      }
    }

    final responses = await Future.wait<dynamic>([
      safeGet(ApiEndpoints.upcomingTests),
      safeGet(ApiEndpoints.dedicationStatus),
      safeGet(ApiEndpoints.myReferrals),
      safeGet(ApiEndpoints.announcements),
      safeGet(ApiEndpoints.promos),
    ]);

    final upcomingData = responses[0];
    if (upcomingData is Map) {
      upcoming = upcomingData['items'] as List? ?? const [];
    }
    final dedicationData = responses[1];
    if (dedicationData is Map) {
      dedication = Map<String, dynamic>.from(dedicationData);
    }
    final referralData = responses[2];
    if (referralData is Map) referrals = referralData;
    final announcementData = responses[3];
    if (announcementData is Map) {
      announcements = announcementData['items'] as List? ?? const [];
    }
    final promoData = responses[4];
    if (promoData is Map) {
      promos = (promoData['items'] as List? ?? const [])
          .map((item) => PromoModel.fromJson(item))
          .toList();
    }

    if (!mounted) return;
    setState(() {
      _upcoming = upcoming;
      _refs = referrals;
      _announcements = announcements;
      _dedication = dedication;
      _promos = promos;
      if (_promos.isEmpty) {
        _activePromoIndex = 0;
      } else if (_activePromoIndex >= _promos.length) {
        _activePromoIndex = _promos.length - 1;
      }
      _loading = false;
    });
    _startPromoTimer();
    _startPromoAutoSlide();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final notificationState = ref.watch(notificationProvider);
    final isPremium = user?.subscriptionActive == true;
    final dailyUnreadCount = notificationState.notifications
        .where((notification) =>
            notification.type == NotifType.dailyPractice &&
            !notification.isRead)
        .length;
    final now = DateTime.now().toUtc();
    final firstName = user?.name.split(' ').first ?? '';

    // Consistency League attendance stays inside View Challenge. The standard
    // dashboard schedule therefore advertises final tests only.
    Map? soonest;
    DateTime? soonestStart, soonestEnd;
    for (final t in _upcoming) {
      if (t['test_type'] == 'mock' || t['test_type'] == 'dedication') continue;
      final start = _parseTestTime(t, 'start_time');
      final end = _parseTestTime(t, 'end_time');
      if (start == null || end == null || end.isBefore(now)) continue;
      if (soonest == null || start.isBefore(soonestStart!)) {
        soonest = t;
        soonestStart = start;
        soonestEnd = end;
      }
    }
    final isLive = soonest != null &&
        soonestStart != null &&
        soonestEnd != null &&
        !now.isBefore(soonestStart) &&
        !now.isAfter(soonestEnd);
    final currentPromo = _promos.isNotEmpty ? _promos[_activePromoIndex] : null;

    final contestBanner = _dedication?['banner'];
    final currentContest = _dedication?['current_contest'];
    final nextContest = _dedication?['next_contest'];
    final hasAvailableContest = contestBanner is Map &&
        contestBanner.isNotEmpty &&
        contestBanner['state']?.toString() != 'no_contest' &&
        ((currentContest is Map &&
                currentContest.isNotEmpty &&
                currentContest['_id'] != null) ||
            (nextContest is Map &&
                nextContest.isNotEmpty &&
                nextContest['_id'] != null));

    final referralCode = _refs?['referral_code'] as String? ?? '';

    return MainScaffold(
      title: 'C Maths',
      body: _loading
          ? const LoadingIndicator()
          : RefreshIndicator(
              onRefresh: _load,
              color: AppColors.blue,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── 1. Welcome Section ────────────────────────────────
                    _WelcomeHeader(
                      firstName: firstName,
                      isPremium: isPremium,
                    ),
                    const SizedBox(height: 20),

                    // ── 2. Offers Section ─────────────────────────────────
                    if (currentPromo != null) ...[
                      _OffersCard(
                        promo: currentPromo,
                        countdown: _promoTimes[currentPromo.id] ??
                            '${currentPromo.countdownHours}h : 00m : 00s',
                        totalPromos: _promos.length,
                        activeIndex: _activePromoIndex,
                        onDotTap: (i) => setState(() => _activePromoIndex = i),
                        onViewTap: () => context.push('/pricing'),
                      ),
                      const SizedBox(height: 16),
                    ] else ...[
                      _OffersEmptyCard(
                          onViewTap: () => context.push('/pricing')),
                      const SizedBox(height: 16),
                    ],

                    // ── 3. Announcement Banner (compact, scrollable) ───────
                    if (_announcements.isNotEmpty) ...[
                      _CompactAnnouncementBanner(
                        announcements: _announcements,
                      ),
                      const SizedBox(height: 16),
                    ],

                    // Keep a compact discovery entry visible whenever an
                    // admin-created current or upcoming contest exists.
                    if (hasAvailableContest) ...[
                      _ConsistencyLeagueBanner(
                        data: Map<String, dynamic>.from(contestBanner),
                        soonest: soonest,
                        soonestStart: soonestStart,
                        isLive: isLive,
                        onTap: () => setState(
                            () => _showContestInline = !_showContestInline),
                        onTestsTap: () => context.go('/tests'),
                      ),
                      if (_showContestInline) ...[
                        const SizedBox(height: 10),
                        _InlineConsistencyLeagueView(
                          initialData: _dedication!,
                          onChanged: _load,
                        ),
                      ],
                      const SizedBox(height: 16),
                    ],

                    // ── 4b. Daily Practice Card ───────────────────────────
                    _DailyPracticeCard(
                      isPremium: isPremium,
                      unreadCount: dailyUnreadCount,
                      onNotificationsTap: () => context.push('/notifications'),
                      onTap: () => context
                          .push(isPremium ? '/daily-practice' : '/pricing'),
                    ),
                    const SizedBox(height: 16),

                    // ── 5. Statistics 2×2 Grid ────────────────────────────
                    _StatisticsGrid(
                      referralCount: _refs?['count'] ?? 0,
                      referralCode: referralCode,
                    ),
                    const SizedBox(height: 20),

                    // ── 6. Quick Access (compact 2×3 grid) ────────────────
                    _QuickAccessSection(
                      isPremium: isPremium,
                      items: const [
                        _QuickItem(
                          icon: Icons.explore_rounded,
                          label: 'Study\nExplorer',
                          color: Color(0xFFE8F0FE),
                          iconColor: Color(0xFF1A73E8),
                          route: '/explorer',
                          isPremiumOnly: true,
                        ),
                        _QuickItem(
                          icon: Icons.assignment_rounded,
                          label: 'Tests',
                          color: Color(0xFFE6F4EA),
                          iconColor: Color(0xFF1E8E3E),
                          route: '/tests',
                          isPremiumOnly: false,
                        ),
                        _QuickItem(
                          icon: Icons.play_circle_rounded,
                          label: 'Videos',
                          color: Color(0xFFFCE8E6),
                          iconColor: Color(0xFFD93025),
                          route: '/videos',
                          isPremiumOnly: true,
                        ),
                        _QuickItem(
                          icon: Icons.bar_chart_rounded,
                          label: 'Analytics',
                          color: Color(0xFFE3F2FD),
                          iconColor: Color(0xFF0288D1),
                          route: '/my-analytics',
                          isPremiumOnly: true,
                        ),
                        _QuickItem(
                          icon: Icons.emoji_events_rounded,
                          label: 'Leaderboard',
                          color: Color(0xFFFFF3E0),
                          iconColor: Color(0xFFF57C00),
                          route: '/leaderboard',
                          isPremiumOnly: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // ── 7. Your Ranking card ──────────────────────────────
                    // ── 8. Continue Learning CTAs ──────────────────────────
                    _GradientCTA(
                      gradient: AppColors.blueVioletGradient,
                      eyebrow: 'INSIGHTS',
                      title: 'Your strengths & weaknesses',
                      subtitle:
                          'See exactly where you shine and what to work on.',
                      actionText: 'View my analytics',
                      backgroundIcon: Icons.bar_chart_rounded,
                      onTap: () => context
                          .push(isPremium ? '/my-analytics' : '/pricing'),
                    ),
                    const SizedBox(height: 12),
                    _GradientCTA(
                      gradient: AppColors.navyPurpleGradient,
                      eyebrow: 'GO PREMIUM',
                      title: 'Unlock finals + videos',
                      subtitle:
                          'Premium members get exclusive content from your admin.',
                      actionText: 'See plans',
                      backgroundIcon: Icons.workspace_premium_rounded,
                      onTap: () => context.push('/pricing'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 1. Welcome Header
// ─────────────────────────────────────────────────────────────────────────────

class _WelcomeHeader extends StatelessWidget {
  final String firstName;
  final bool isPremium;
  const _WelcomeHeader({required this.firstName, required this.isPremium});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'WELCOME BACK',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2.5,
                  color: AppColors.blue,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Hey, $firstName! 👋',
                style: GoogleFonts.fraunces(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      gradient: isPremium
                          ? const LinearGradient(colors: [
                              Color(0xFF7C3AED),
                              Color(0xFF1A73E8),
                            ])
                          : null,
                      color: isPremium ? null : AppColors.slate100,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isPremium
                              ? Icons.workspace_premium_rounded
                              : Icons.person_outline_rounded,
                          size: 11,
                          color: isPremium ? Colors.white : AppColors.slate500,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          isPremium ? 'Premium' : 'Free Plan',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color:
                                isPremium ? Colors.white : AppColors.slate500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '· Your personalised study space',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: AppColors.slate400,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 2. Featured Announcement Banner (auto-scrolling cards)
// ─────────────────────────────────────────────────────────────────────────────

class _CompactAnnouncementBanner extends StatefulWidget {
  final List announcements;
  const _CompactAnnouncementBanner({required this.announcements});

  @override
  State<_CompactAnnouncementBanner> createState() =>
      _CompactAnnouncementBannerState();
}

class _CompactAnnouncementBannerState
    extends State<_CompactAnnouncementBanner> {
  static const _autoScrollInterval = Duration(seconds: 8);
  late final PageController _pageController;
  Timer? _autoScrollTimer;
  late int _page;
  int _activeIndex = 0;
  bool _preloadStarted = false;

  @override
  void initState() {
    super.initState();
    // Start far from either edge so the ticker can also be swiped backwards.
    _page = widget.announcements.length > 1
        ? widget.announcements.length * 1000
        : 0;
    _pageController = PageController(
      initialPage: _page,
      viewportFraction: widget.announcements.length > 1 ? 0.92 : 1,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_preloadStarted) {
      _preloadStarted = true;
      _preloadImagesAndStart();
    }
  }

  @override
  void didUpdateWidget(covariant _CompactAnnouncementBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.announcements.length != widget.announcements.length) {
      _autoScrollTimer?.cancel();
      _preloadImagesAndStart();
    }
  }

  Future<void> _preloadImagesAndStart() async {
    final imageUrls = widget.announcements
        .map((item) => (item['image_url'] as String?)?.trim() ?? '')
        .where((url) => url.isNotEmpty)
        .toSet();

    await Future.wait(
      imageUrls.map((url) async {
        try {
          if (url.startsWith('/')) {
            await _AnnouncementImage.loadInternalImage(url);
          } else if (mounted) {
            await precacheImage(NetworkImage(url), context);
          }
        } catch (_) {
          // A failed image must not prevent the remaining announcements.
        }
      }),
    );

    if (mounted) _startAutoScroll();
  }

  void _startAutoScroll() {
    _autoScrollTimer?.cancel();
    if (widget.announcements.length <= 1) return;

    _autoScrollTimer = Timer.periodic(_autoScrollInterval, (_) {
      if (!mounted || !_pageController.hasClients) return;
      if (!TickerMode.valuesOf(context).enabled ||
          MediaQuery.disableAnimationsOf(context) ||
          _pageController.position.isScrollingNotifier.value) {
        return;
      }

      _page += 1;
      _pageController.animateToPage(
        _page,
        duration: const Duration(milliseconds: 550),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  void _showAnnouncementDetails(Map announcement) {
    final title = announcement['title']?.toString().trim() ?? '';
    final body = announcement['body']?.toString().trim() ?? '';
    final imageUrl = announcement['image_url']?.toString().trim() ?? '';
    final createdAt = announcement['created_at']?.toString();
    String dateLabel = '';

    if (createdAt != null && createdAt.isNotEmpty) {
      try {
        final date = DateTime.parse(createdAt).toLocal();
        const months = [
          '',
          'January',
          'February',
          'March',
          'April',
          'May',
          'June',
          'July',
          'August',
          'September',
          'October',
          'November',
          'December',
        ];
        dateLabel = '${date.day} ${months[date.month]} ${date.year}';
      } catch (_) {}
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DraggableScrollableSheet(
        initialChildSize: imageUrl.isEmpty ? 0.48 : 0.75,
        minChildSize: 0.38,
        maxChildSize: 0.92,
        expand: false,
        builder: (context, scrollController) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 10, 4),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.slate300,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      icon: const Icon(Icons.close_rounded),
                      color: AppColors.slate600,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                  children: [
                    if (imageUrl.isNotEmpty) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: _AnnouncementImage(
                          imageUrl: imageUrl,
                          width: double.infinity,
                          height: 230,
                          borderRadius: BorderRadius.zero,
                          fit: BoxFit.contain,
                          backgroundColor: const Color(0xFF07112F),
                        ),
                      ),
                      const SizedBox(height: 20),
                    ],
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF7DB),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.campaign_rounded,
                                size: 15,
                                color: Color(0xFFD97706),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'ANNOUNCEMENT',
                                style: GoogleFonts.inter(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFFD97706),
                                  letterSpacing: 1,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (dateLabel.isNotEmpty) ...[
                          const Spacer(),
                          Text(
                            dateLabel,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: AppColors.slate500,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      title.isEmpty ? 'Announcement' : title,
                      style: GoogleFonts.fraunces(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                        height: 1.15,
                      ),
                    ),
                    if (body.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        body,
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          height: 1.55,
                          color: AppColors.slate600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _autoScrollTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final announcements = widget.announcements;
    return SizedBox(
      height: 284,
      child: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _pageController,
              padEnds: false,
              physics: const BouncingScrollPhysics(),
              onPageChanged: (page) {
                _page = page;
                final nextIndex = page % announcements.length;
                if (_activeIndex != nextIndex && mounted) {
                  setState(() => _activeIndex = nextIndex);
                }
              },
              itemBuilder: (context, i) {
                final a = announcements[i % announcements.length];
                final title = (a['title'] as String?) ?? '';
                final body = (a['body'] as String?) ?? '';
                final imageUrl = (a['image_url'] as String?)?.trim() ?? '';
                final createdAt = a['created_at'] as String?;
                String dateStr = '';
                if (createdAt != null) {
                  try {
                    final dt = DateTime.parse(createdAt).toLocal();
                    const months = [
                      '',
                      'Jan',
                      'Feb',
                      'Mar',
                      'Apr',
                      'May',
                      'Jun',
                      'Jul',
                      'Aug',
                      'Sep',
                      'Oct',
                      'Nov',
                      'Dec'
                    ];
                    dateStr = '${dt.day} ${months[dt.month]}';
                  } catch (_) {}
                }
                return Padding(
                  padding: EdgeInsets.only(
                    right: announcements.length > 1 ? 12 : 0,
                    bottom: 6,
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => _showAnnouncementDetails(a as Map),
                      borderRadius: BorderRadius.circular(20),
                      child: Ink(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppColors.slate200),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF0F1B4C).withAlpha(28),
                              blurRadius: 18,
                              offset: const Offset(0, 7),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(19),
                          child: Column(
                            children: [
                              SizedBox(
                                height: 190,
                                width: double.infinity,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    if (imageUrl.isNotEmpty)
                                      _AnnouncementImage(
                                        imageUrl: imageUrl,
                                        width: double.infinity,
                                        height: 190,
                                        borderRadius: BorderRadius.zero,
                                        fit: BoxFit.contain,
                                        backgroundColor:
                                            const Color(0xFF07112F),
                                      )
                                    else
                                      Container(
                                        decoration: const BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                            colors: [
                                              Color(0xFF0F1B4C),
                                              Color(0xFF1E3A8A),
                                              Color(0xFF4C1D95),
                                            ],
                                          ),
                                        ),
                                        child: Stack(
                                          children: [
                                            Positioned(
                                              right: -16,
                                              bottom: -22,
                                              child: Icon(
                                                Icons.campaign_rounded,
                                                size: 150,
                                                color:
                                                    Colors.white.withAlpha(18),
                                              ),
                                            ),
                                            const Center(
                                              child: Icon(
                                                Icons.campaign_rounded,
                                                color: Colors.white,
                                                size: 58,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    Positioned(
                                      left: 12,
                                      top: 12,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF0F1B4C)
                                              .withAlpha(210),
                                          borderRadius:
                                              BorderRadius.circular(99),
                                          border: Border.all(
                                            color: Colors.white.withAlpha(55),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              Icons.campaign_rounded,
                                              size: 12,
                                              color: Color(0xFFFBBF24),
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              'ANNOUNCEMENT',
                                              style: GoogleFonts.inter(
                                                fontSize: 9,
                                                fontWeight: FontWeight.w700,
                                                color: Colors.white,
                                                letterSpacing: 1,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    if (dateStr.isNotEmpty)
                                      Positioned(
                                        right: 12,
                                        top: 12,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 9,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF0F1B4C)
                                                .withAlpha(190),
                                            borderRadius:
                                                BorderRadius.circular(99),
                                          ),
                                          child: Text(
                                            dateStr,
                                            style: GoogleFonts.inter(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(14, 10, 12, 9),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Text(
                                              title,
                                              style: GoogleFonts.fraunces(
                                                fontSize: 17,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.navy,
                                                height: 1.1,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            if (body.isNotEmpty) ...[
                                              const SizedBox(height: 4),
                                              Text(
                                                body,
                                                style: GoogleFonts.inter(
                                                  fontSize: 11.5,
                                                  height: 1.25,
                                                  color: AppColors.slate500,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        width: 34,
                                        height: 34,
                                        decoration: BoxDecoration(
                                          color: AppColors.navy,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: const Icon(
                                          Icons.arrow_forward_rounded,
                                          color: Colors.white,
                                          size: 18,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (announcements.length > 1) ...[
            const SizedBox(height: 7),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                announcements.length,
                (index) => AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: index == _activeIndex ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: index == _activeIndex
                        ? AppColors.navy
                        : AppColors.slate300,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 3a. Offers Card (when promos exist)
// ─────────────────────────────────────────────────────────────────────────────

class _AnnouncementImage extends StatefulWidget {
  final String imageUrl;
  final double? width;
  final double height;
  final BorderRadius borderRadius;
  final BoxFit fit;
  final Color backgroundColor;

  const _AnnouncementImage({
    required this.imageUrl,
    this.width,
    this.height = 48,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    this.fit = BoxFit.cover,
    this.backgroundColor = const Color(0xFF0F1B4C),
  });

  static final Map<String, Future<Uint8List>> _internalImageCache = {};

  static Future<Uint8List> loadInternalImage(String imageUrl) {
    return _internalImageCache.putIfAbsent(imageUrl, () async {
      try {
        final response = await dioClient.get(
          imageUrl,
          options: Options(
            responseType: ResponseType.bytes,
            headers: const {'Accept': 'image/*'},
          ),
        );
        final bytes = response.data;
        if (bytes is Uint8List) return bytes;
        if (bytes is List<int>) return Uint8List.fromList(bytes);
        throw StateError(
            'The announcement image response was not binary data.');
      } catch (_) {
        _internalImageCache.remove(imageUrl);
        rethrow;
      }
    });
  }

  @override
  State<_AnnouncementImage> createState() => _AnnouncementImageState();
}

class _AnnouncementImageState extends State<_AnnouncementImage> {
  Future<Uint8List>? _internalImage;

  bool get _isInternal => widget.imageUrl.startsWith('/');

  @override
  void initState() {
    super.initState();
    if (_isInternal) {
      _internalImage = _AnnouncementImage.loadInternalImage(widget.imageUrl);
    }
  }

  @override
  void didUpdateWidget(covariant _AnnouncementImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _internalImage = _isInternal
          ? _AnnouncementImage.loadInternalImage(widget.imageUrl)
          : null;
    }
  }

  Widget _fallback() => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: widget.backgroundColor,
          borderRadius: widget.borderRadius,
        ),
        child: const Icon(
          Icons.image_not_supported_outlined,
          size: 20,
          color: Colors.white70,
        ),
      );

  Widget _frame(Widget image) => ClipRRect(
        borderRadius: widget.borderRadius,
        child: ColoredBox(
          color: widget.backgroundColor,
          child: SizedBox(
            width: widget.width,
            height: widget.height,
            child: image,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (!_isInternal) {
      return _frame(Image.network(
        widget.imageUrl,
        fit: widget.fit,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _fallback(),
      ));
    }

    return FutureBuilder<Uint8List>(
      future: _internalImage,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return _frame(Image.memory(
            snapshot.data!,
            fit: widget.fit,
            gaplessPlayback: true,
          ));
        }
        if (snapshot.hasError) return _fallback();
        return _frame(Container(
          color: Colors.white.withAlpha(18),
          alignment: Alignment.center,
          child: const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.white70,
            ),
          ),
        ));
      },
    );
  }
}

class _OffersCard extends StatelessWidget {
  final PromoModel promo;
  final String countdown;
  final int totalPromos;
  final int activeIndex;
  final ValueChanged<int> onDotTap;
  final VoidCallback onViewTap;

  const _OffersCard({
    required this.promo,
    required this.countdown,
    required this.totalPromos,
    required this.activeIndex,
    required this.onDotTap,
    required this.onViewTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: [0.0, 0.5, 1.0],
          colors: [
            Color(0xFF0F1B4C),
            Color(0xFF1E3A8A),
            Color(0xFF4C1D95),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Stack(
        children: [
          // Background icon
          Positioned(
            right: -16,
            top: -16,
            child: Icon(
              Icons.card_giftcard_rounded,
              size: 110,
              color: Colors.white.withAlpha(18),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFBBF24).withAlpha(30),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(
                            color: const Color(0xFFFBBF24).withAlpha(80)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.local_offer_rounded,
                              size: 12, color: Color(0xFFFBBF24)),
                          const SizedBox(width: 5),
                          Text(
                            'SPECIAL OFFER',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFFFBBF24),
                              letterSpacing: 1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  promo.title,
                  style: GoogleFonts.fraunces(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  promo.subtitle,
                  style: GoogleFonts.inter(
                      fontSize: 13, color: const Color(0xFFCBD5E1)),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    // Code badge
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(15),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: const Color(0xFFF59E0B).withAlpha(80)),
                      ),
                      child: Text(
                        promo.code,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFFBBF24),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Countdown
                    Text(
                      'Ends in: $countdown',
                      style: GoogleFonts.inter(
                          fontSize: 11, color: Colors.white60),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    ElevatedButton(
                      onPressed: onViewTap,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFBBF24),
                        foregroundColor: const Color(0xFF0F1B4C),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 10),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(99)),
                        elevation: 0,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('View Offer',
                              style: GoogleFonts.inter(
                                  fontSize: 12, fontWeight: FontWeight.w700)),
                          const SizedBox(width: 5),
                          const Icon(Icons.arrow_forward_rounded, size: 13),
                        ],
                      ),
                    ),
                    if (totalPromos > 1) ...[
                      const SizedBox(width: 14),
                      ...List.generate(
                        totalPromos,
                        (i) => GestureDetector(
                          onTap: () => onDotTap(i),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: i == activeIndex ? 16 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: i == activeIndex
                                  ? Colors.white
                                  : Colors.white.withAlpha(60),
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 3b. Offers Empty State Card
// ─────────────────────────────────────────────────────────────────────────────

class _OffersEmptyCard extends StatelessWidget {
  final VoidCallback onViewTap;
  const _OffersEmptyCard({required this.onViewTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.slate200),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withAlpha(6),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.violet.withAlpha(15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.card_giftcard_rounded,
                size: 20, color: AppColors.violet),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'No offers right now',
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.navy,
                  ),
                ),
                Text(
                  'Check back soon for exclusive deals',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: AppColors.slate500,
                  ),
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: onViewTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                gradient: AppColors.blueVioletGradient,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                'View Plans',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 4. Test Schedule Card
// ─────────────────────────────────────────────────────────────────────────────

class _ConsistencyLeagueBanner extends StatelessWidget {
  final Map<String, dynamic> data;
  final Map? soonest;
  final DateTime? soonestStart;
  final bool isLive;
  final VoidCallback onTap;
  final VoidCallback onTestsTap;

  const _ConsistencyLeagueBanner({
    required this.data,
    required this.soonest,
    required this.soonestStart,
    required this.isLive,
    required this.onTap,
    required this.onTestsTap,
  });

  @override
  Widget build(BuildContext context) {
    final state = data['state']?.toString() ?? 'registration_closed';
    final joined = state == 'active' || state == 'joined_upcoming';
    final canJoin = state == 'registration_open';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE9D5FF)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7C3AED).withAlpha(18),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: const Color(0xFFF3E8FF),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.emoji_events_rounded,
              color: AppColors.violet, size: 22),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('CONSISTENCY CONTEST',
                  style: GoogleFonts.inter(
                      fontSize: 8.5,
                      letterSpacing: 1.25,
                      fontWeight: FontWeight.w700,
                      color: AppColors.violet)),
              const SizedBox(height: 2),
              Text(data['title']?.toString() ?? 'Consistency League',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.fraunces(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy)),
            ],
          ),
        ),
        const SizedBox(width: 8),
        ElevatedButton(
          onPressed: onTap,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.violet,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: Text(
            joined
                ? 'View Contest'
                : canJoin
                    ? 'Join Now'
                    : 'View',
            style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ),
      ]),
    );
  }
}

class _InlineConsistencyLeagueView extends StatefulWidget {
  final Map<String, dynamic> initialData;
  final Future<void> Function() onChanged;

  const _InlineConsistencyLeagueView({
    required this.initialData,
    required this.onChanged,
  });

  @override
  State<_InlineConsistencyLeagueView> createState() =>
      _InlineConsistencyLeagueViewState();
}

class _InlineConsistencyLeagueViewState
    extends State<_InlineConsistencyLeagueView> {
  late Map<String, dynamic> _data = widget.initialData;
  List<dynamic> _history = const [];
  List<dynamic> _tests = const [];
  bool _loading = true;
  bool _joining = false;
  bool _showDetails = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final responses = await Future.wait([
        dioClient.get(ApiEndpoints.dedicationStatus),
        dioClient.get(ApiEndpoints.dedicationHistory),
        dioClient.get(ApiEndpoints.tests),
      ]);
      if (!mounted) return;
      setState(() {
        _data = Map<String, dynamic>.from(responses[0].data as Map);
        _history = (responses[1].data['items'] as List?) ?? const [];
        _tests = (responses[2].data['items'] as List?) ?? const [];
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _join() async {
    if (_joining) return;
    setState(() => _joining = true);
    try {
      await dioClient.post(ApiEndpoints.dedicationJoin);
      await _refresh();
      await widget.onChanged();
    } catch (error) {
      if (mounted) showToast(context, formatApiError(error), isError: true);
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  Map<String, dynamic> get _banner =>
      Map<String, dynamic>.from((_data['banner'] as Map?) ?? const {});

  Map<String, dynamic> get _contest {
    final current = _data['current_contest'];
    if (current is Map) return Map<String, dynamic>.from(current);
    final next = _data['next_contest'];
    if (next is Map) return Map<String, dynamic>.from(next);
    return const {};
  }

  List<dynamic> get _rounds =>
      ((_data['contest_stats'] as Map?)?['round_stats'] as List?) ?? const [];

  Map<String, dynamic>? get _myHistory {
    final id = _contest['_id']?.toString();
    for (final item in _history.whereType<Map>()) {
      if (id == null || item['poll_id']?.toString() == id) {
        return Map<String, dynamic>.from(item);
      }
    }
    return null;
  }

  Map<String, dynamic>? get _launchTest {
    final now = DateTime.now().toUtc();
    final tests =
        _tests.whereType<Map>().map((e) => Map<String, dynamic>.from(e));
    for (final test in tests) {
      final start = _parseTestTime(test, 'start_time');
      final end = _parseTestTime(test, 'end_time');
      if (start != null &&
          end != null &&
          !now.isBefore(start) &&
          !now.isAfter(end)) return test;
    }
    for (final test in tests) {
      final start = _parseTestTime(test, 'start_time');
      if (start != null && start.isAfter(now)) return test;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LinearProgressIndicator(minHeight: 2);
    final state = _banner['state']?.toString() ?? 'registration_closed';
    final active = state == 'active';
    final canJoin = state == 'registration_open';
    final contest = _contest;
    final percentage = (((_data['contest_stats']
                as Map?)?['maintaining_percentage'] as num?) ??
            (_banner['maintaining_percentage'] as num?) ??
            0)
        .toDouble()
        .clamp(0, 100)
        .toDouble();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F7FF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE9D5FF)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(contest['title']?.toString() ?? 'Consistency League',
            style: GoogleFonts.fraunces(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: AppColors.navy)),
        const SizedBox(height: 8),
        Text(
            'Prize: ${contest['prize']?.toString().trim().isNotEmpty == true ? contest['prize'] : 'Prize announced by admin'}',
            style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.violet)),
        Text('Starts from ${_contestStartLabelInline(contest)}',
            style: GoogleFonts.inter(fontSize: 11, color: AppColors.slate500)),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _showHowItWorksInline,
          icon: const Icon(Icons.info_outline_rounded, size: 17),
          label: const Text('How it Works'),
        ),
        if (canJoin) ...[
          const SizedBox(height: 8),
          SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _joining ? null : _join,
                child: Text(_joining ? 'Joining...' : 'Join Now'),
              )),
        ],
        if (active) ...[
          const SizedBox(height: 14),
          Text('MY PERFORMANCE', style: _sectionStyle()),
          const SizedBox(height: 6),
          ...((_myHistory?['daily_history'] as List?) ?? const [])
              .map(_performanceRow),
          if (((_myHistory?['daily_history'] as List?) ?? const []).isEmpty)
            Text('No submitted daily quiz yet.',
                style:
                    GoogleFonts.inter(fontSize: 12, color: AppColors.slate500)),
          const SizedBox(height: 14),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('ACTIVE STUDENTS', style: _sectionStyle()),
            Text('${percentage.toStringAsFixed(percentage % 1 == 0 ? 0 : 1)}%',
                style: GoogleFonts.inter(
                    fontWeight: FontWeight.w800, color: AppColors.blue)),
          ]),
          const SizedBox(height: 6),
          Stack(alignment: Alignment.center, children: [
            ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                    value: percentage / 100,
                    minHeight: 18,
                    backgroundColor: AppColors.slate200,
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(AppColors.blue))),
            Text('100% scale',
                style: GoogleFonts.inter(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: Colors.white)),
          ]),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _rounds.isEmpty
                ? null
                : () => setState(() => _showDetails = !_showDetails),
            icon: const Icon(Icons.analytics_outlined, size: 17),
            label:
                Text(_showDetails ? 'Hide Contest Details' : 'Contest Details'),
          ),
          if (_showDetails) ...[
            const SizedBox(height: 8),
            ..._rounds.map(_roundRow),
          ],
          const SizedBox(height: 12),
          _testLauncher(),
        ],
      ]),
    );
  }

  TextStyle _sectionStyle() => GoogleFonts.inter(
      fontSize: 9,
      letterSpacing: 1.1,
      fontWeight: FontWeight.w800,
      color: AppColors.slate500);

  Widget _performanceRow(dynamic value) {
    final row = Map<String, dynamic>.from(value as Map);
    final date = row['date']?.toString() ?? '-';
    final attended = row['attended'] == true || row['completed'] == true;
    final correct = row['correct_count'];
    final total = row['total_questions'];
    final score = correct != null && total != null
        ? '$correct/$total'
        : '${row['percent'] ?? 0}%';
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          SizedBox(
              width: 78,
              child: Text(date,
                  style: GoogleFonts.inter(
                      fontSize: 12, fontWeight: FontWeight.w700))),
          Icon(attended ? Icons.check_circle_rounded : Icons.cancel_rounded,
              size: 18, color: attended ? AppColors.success : AppColors.error),
          const SizedBox(width: 8),
          Text('Score: $score',
              style: GoogleFonts.inter(fontSize: 12, color: AppColors.navy)),
        ]));
  }

  Widget _roundRow(dynamic value) {
    final row = Map<String, dynamic>.from(value as Map);
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(
              child: Text(row['date']?.toString() ?? '-',
                  style: GoogleFonts.inter(
                      fontSize: 11, fontWeight: FontWeight.w700))),
          Text(
              '${row['before_percentage'] ?? 0}% → ${row['after_percentage'] ?? 0}%',
              style: GoogleFonts.inter(fontSize: 11, color: AppColors.navy)),
        ]));
  }

  Widget _testLauncher() {
    final test = _launchTest;
    if (test == null)
      return Text(
          'The daily quiz will appear here when the admin publishes it.',
          style: GoogleFonts.inter(fontSize: 12, color: AppColors.slate500));
    final start = _parseTestTime(test, 'start_time');
    final end = _parseTestTime(test, 'end_time');
    final now = DateTime.now().toUtc();
    final live = start != null &&
        end != null &&
        !now.isBefore(start) &&
        !now.isAfter(end);
    final id = (test['_id'] ?? test['id']).toString();
    return Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          const Icon(Icons.assignment_outlined, color: AppColors.blue),
          const SizedBox(width: 8),
          Expanded(
              child: Text(test['title']?.toString() ?? 'Daily Quiz',
                  style: GoogleFonts.inter(
                      fontSize: 12, fontWeight: FontWeight.w700))),
          ElevatedButton(
              onPressed: live ? () => context.push('/tests/$id/live') : null,
              child: Text(live ? 'Start Test' : 'Starts Soon')),
        ]));
  }

  String _contestStartLabelInline(Map<String, dynamic> contest) =>
      '${contest['contest_start_date'] ?? ''} ${contest['contest_start_time'] ?? ''}'
              .trim()
              .isEmpty
          ? 'set by admin'
          : '${contest['contest_start_date']} ${contest['contest_start_time'] ?? ''} IST';

  void _showHowItWorksInline() => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (context) => const Padding(
          padding: EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('How it works',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              SizedBox(height: 12),
              Text('• Everyone uses the same published daily test.\n'
                  '• Keep activity on consecutive days to grow your streak.\n'
                  '• Missing a day or scoring below 50% removes you from the contest.\n'
                  '• Removed students keep their history and wait for the next contest.'),
              SizedBox(height: 20),
            ],
          ),
        ),
      );
}

class _ConsistencyLeagueBannerLegacy extends StatelessWidget {
  final Map<String, dynamic> data;
  final Map? soonest;
  final DateTime? soonestStart;
  final bool isLive;
  final VoidCallback onTap;
  final VoidCallback onTestsTap;

  const _ConsistencyLeagueBannerLegacy({
    required this.data,
    required this.soonest,
    required this.soonestStart,
    required this.isLive,
    required this.onTap,
    required this.onTestsTap,
  });

  @override
  Widget build(BuildContext context) {
    final state = data['state']?.toString() ?? 'registration_closed';
    final active = state == 'active';
    final removed = state == 'eliminated';
    const challengeLabel = 'CONSISTENCY LEAGUE CONTEST';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: active
              ? const [Color(0xFF065F46), Color(0xFF059669), Color(0xFF10B981)]
              : const [Color(0xFF991B1B), Color(0xFFDC2626), Color(0xFFEF4444)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4338CA).withAlpha(45),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(28),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(Icons.local_fire_department_rounded,
                    color: Color(0xFFFBBF24), size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(challengeLabel,
                        style: GoogleFonts.inter(
                            fontSize: 9,
                            letterSpacing: 1.6,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFFFDE68A))),
                    const SizedBox(height: 2),
                    Text(data['title']?.toString() ?? 'Consistency League',
                        style: GoogleFonts.fraunces(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Colors.white)),
                  ],
                ),
              ),
              if (active)
                Text('${data['streak_days'] ?? 0}-day streak',
                    style: GoogleFonts.fraunces(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: Colors.white)),
            ],
          ),
          if (active) ...[
            const SizedBox(height: 8),
            Text(data['message']?.toString() ?? '',
                style: GoogleFonts.inter(
                    fontSize: 11,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                    color: Colors.white.withAlpha(225))),
          ],
          const SizedBox(height: 7),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: active ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(data['status_label']?.toString() ?? 'Not Joined',
                style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: active
                        ? const Color(0xFF166534)
                        : const Color(0xFF991B1B))),
          ),
          if (active) ...[
            const SizedBox(height: 9),
            Row(children: [
              _ConsistencyMetric(
                  label: 'YOUR STREAK',
                  value: '${data['streak_days'] ?? 0} days'),
              const SizedBox(width: 24),
              _ConsistencyMetric(
                  label: 'STILL ACTIVE',
                  value: '${data['maintaining_percentage'] ?? 0}%'),
            ]),
            const SizedBox(height: 9),
            InkWell(
              onTap: onTestsTap,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                    color: Colors.white.withAlpha(28),
                    borderRadius: BorderRadius.circular(10)),
                child: Row(children: [
                  const Icon(Icons.event_note_rounded,
                      size: 17, color: Color(0xFFFDE68A)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      soonest == null
                          ? 'No scheduled test — open Tests'
                          : '${isLive ? 'LIVE' : 'NEXT'}: ${soonest!['title'] ?? 'Scheduled Test'}${soonestStart == null ? '' : ' • ${_fmtDate(soonestStart!)} ${_fmtTime(soonestStart!)}'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white),
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded,
                      size: 18, color: Colors.white),
                ]),
              ),
            ),
          ],
          const SizedBox(height: 9),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onTap,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFBBF24),
                disabledBackgroundColor: Colors.white.withAlpha(28),
                foregroundColor: AppColors.navy,
                disabledForegroundColor: Colors.white.withAlpha(180),
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 8),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(
                  removed
                      ? 'View Contest History'
                      : active
                          ? 'View Contest'
                          : 'View Contest / Join',
                  style: GoogleFonts.inter(
                      fontSize: 13, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConsistencyMetric extends StatelessWidget {
  final String label;
  final String value;

  const _ConsistencyMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: GoogleFonts.inter(
                  fontSize: 8,
                  letterSpacing: 1.2,
                  color: Colors.white.withAlpha(150))),
          Text(value,
              style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.white)),
        ],
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// 4b. Daily Practice Card (Premium Only)
// ─────────────────────────────────────────────────────────────────────────────

class _DailyPracticeCard extends StatelessWidget {
  final bool isPremium;
  final int unreadCount;
  final VoidCallback onNotificationsTap;
  final VoidCallback onTap;

  const _DailyPracticeCard({
    required this.isPremium,
    required this.unreadCount,
    required this.onNotificationsTap,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFFDE68A).withAlpha(180)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFF59E0B).withAlpha(20),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Subtle background icon
          Positioned(
            right: -10,
            top: -10,
            child: Icon(
              Icons.auto_stories_rounded,
              size: 90,
              color: const Color(0xFFFBBF24).withAlpha(22),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                // Left accent icon area
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFFFBBF24), Color(0xFFF97316)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Center(
                    child: Text(
                      '⭐',
                      style: TextStyle(fontSize: 24),
                    ),
                  ),
                ),
                const SizedBox(width: 14),

                // Middle text content
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'DAILY PRACTICE',
                              style: GoogleFonts.inter(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.5,
                                color: const Color(0xFFF59E0B),
                              ),
                            ),
                          ),
                          _DailyNotificationIcon(
                            unreadCount: unreadCount,
                            onTap: onNotificationsTap,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Practice Today\'s Question',
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Solve today\'s featured question and improve your score.',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: AppColors.slate500,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),

                // Practice Now button
                GestureDetector(
                  onTap: onTap,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFBBF24), Color(0xFFF97316)],
                      ),
                      borderRadius: BorderRadius.circular(99),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFF59E0B).withAlpha(60),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!isPremium)
                          const Icon(Icons.lock_rounded,
                              size: 13, color: Color(0xFF0F1B4C)),
                        if (!isPremium) const SizedBox(width: 4),
                        Text(
                          'Practice Now',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF0F1B4C),
                          ),
                        ),
                        if (isPremium) ...[
                          const SizedBox(width: 4),
                          const Icon(Icons.arrow_forward_rounded,
                              size: 13, color: Color(0xFF0F1B4C)),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 5. Statistics 2×2 Grid
// ─────────────────────────────────────────────────────────────────────────────

class _DailyNotificationIcon extends StatelessWidget {
  final int unreadCount;
  final VoidCallback onTap;

  const _DailyNotificationIcon({
    required this.unreadCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: unreadCount > 0
          ? '$unreadCount unread Daily Practice notifications'
          : 'Daily Practice notifications',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7E6),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: const Icon(
                Icons.notifications_active_rounded,
                size: 16,
                color: Color(0xFFF59E0B),
              ),
            ),
            if (unreadCount > 0)
              Positioned(
                right: -5,
                top: -6,
                child: Container(
                  constraints:
                      const BoxConstraints(minWidth: 17, minHeight: 17),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.error,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: Text(
                    unreadCount > 99 ? '99+' : '$unreadCount',
                    style: GoogleFonts.inter(
                      fontSize: 8,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StatisticsGrid extends StatelessWidget {
  final int referralCount;
  final String referralCode;

  const _StatisticsGrid({
    required this.referralCount,
    required this.referralCode,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'STATISTICS',
          style: GoogleFonts.inter(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 2,
            color: AppColors.violet,
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final cardWidth = (constraints.maxWidth - 12) / 2;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: cardWidth,
                  child: StatCard(
                    icon: Icons.group_rounded,
                    label: 'Referrals',
                    value: '$referralCount',
                    iconColor: AppColors.navy,
                  ),
                ),
                SizedBox(
                  width: cardWidth,
                  child: _ReferralCodeCard(code: referralCode),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Referral Code Card with Copy Button
// ─────────────────────────────────────────────────────────────────────────────

class _ReferralCodeCard extends StatelessWidget {
  final String code;
  const _ReferralCodeCard({required this.code});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.slate200),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withAlpha(10),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  'REFERRAL CODE',
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                    color: AppColors.slate500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      AppColors.violet.withAlpha(30),
                      AppColors.violet.withAlpha(40),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Center(
                  child: Icon(Icons.stars_rounded,
                      size: 20, color: AppColors.violet),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              code.isEmpty ? '—' : code,
              style: GoogleFonts.jetBrainsMono(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () {
              if (code.isEmpty) return;
              Clipboard.setData(ClipboardData(text: code));
              ScaffoldMessenger.of(context).clearSnackBars();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Row(
                    children: [
                      const Icon(Icons.check_circle_outline,
                          color: Colors.white, size: 16),
                      const SizedBox(width: 8),
                      Text(
                        'Referral code copied.',
                        style: GoogleFonts.inter(
                            color: Colors.white, fontSize: 13),
                      ),
                    ],
                  ),
                  backgroundColor: AppColors.navy,
                  behavior: SnackBarBehavior.floating,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  margin: const EdgeInsets.all(16),
                  duration: const Duration(seconds: 2),
                ),
              );
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.slate100,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.copy_rounded,
                      size: 12, color: AppColors.slate500),
                  const SizedBox(width: 5),
                  Text(
                    'Copy Code',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.slate600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 6. Quick Access Section (compact 2×3 grid ~95×95)
// ─────────────────────────────────────────────────────────────────────────────

class _QuickItem {
  final IconData icon;
  final String label;
  final Color color;
  final Color iconColor;
  final String route;
  final bool isPremiumOnly;

  const _QuickItem({
    required this.icon,
    required this.label,
    required this.color,
    required this.iconColor,
    required this.route,
    required this.isPremiumOnly,
  });
}

class _QuickAccessSection extends ConsumerWidget {
  final List<_QuickItem> items;
  final bool isPremium;
  const _QuickAccessSection({required this.items, required this.isPremium});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'QUICK ACCESS',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.8,
                color: AppColors.violet,
              ),
            ),
            GestureDetector(
              onTap: () => context.push(isPremium ? '/explorer' : '/pricing'),
              child: Row(
                children: [
                  Text(
                    'View All',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.blue,
                    ),
                  ),
                  const SizedBox(width: 2),
                  const Icon(Icons.arrow_outward_rounded,
                      size: 14, color: AppColors.blue),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            // Always 3 columns → ~95px wide cards
            const cols = 3;
            const spacing = 10.0;
            final cardWidth =
                (constraints.maxWidth - spacing * (cols - 1)) / cols;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: items
                  .map((item) => SizedBox(
                        width: cardWidth,
                        child: _QuickAccessCard(
                          item: item,
                          isPremium: isPremium,
                        ),
                      ))
                  .toList(),
            );
          },
        ),
      ],
    );
  }
}

class _QuickAccessCard extends StatefulWidget {
  final _QuickItem item;
  final bool isPremium;
  const _QuickAccessCard({required this.item, required this.isPremium});

  @override
  State<_QuickAccessCard> createState() => _QuickAccessCardState();
}

class _QuickAccessCardState extends State<_QuickAccessCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
      lowerBound: 0.0,
      upperBound: 1.0,
    );
    _scale = Tween<double>(begin: 1.0, end: 0.94).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _onTapDown(TapDownDetails _) => _ctrl.forward();
  void _onTapUp(TapUpDetails _) => _ctrl.reverse();
  void _onTapCancel() => _ctrl.reverse();

  @override
  Widget build(BuildContext context) {
    final isLocked = widget.item.isPremiumOnly && !widget.isPremium;

    return GestureDetector(
      onTapDown: _onTapDown,
      onTapUp: _onTapUp,
      onTapCancel: _onTapCancel,
      onTap: () => context.push(isLocked ? '/pricing' : widget.item.route),
      child: AnimatedBuilder(
        animation: _scale,
        builder: (_, child) =>
            Transform.scale(scale: _scale.value, child: child),
        child: Container(
          // Target: ~95×95 — achieved via padding + constrained icon
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          decoration: BoxDecoration(
            color: widget.item.color,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: widget.item.iconColor.withAlpha(30), width: 1),
            boxShadow: [
              BoxShadow(
                color: widget.item.iconColor.withAlpha(15),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                alignment: Alignment.topRight,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: widget.item.iconColor.withAlpha(22),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      widget.item.icon,
                      color: widget.item.iconColor,
                      size: 18,
                    ),
                  ),
                  // Premium lock badge
                  if (isLocked)
                    Positioned(
                      top: 0,
                      right: 0,
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          gradient: AppColors.navyPurpleGradient,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                        child: const Icon(Icons.lock_rounded,
                            size: 8, color: Colors.white),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                widget.item.label,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.navy,
                  height: 1.3,
                ),
              ),
              if (isLocked) ...[
                const SizedBox(height: 3),
                Text(
                  'Premium',
                  style: GoogleFonts.inter(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: AppColors.violet,
                    letterSpacing: 0.3,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Gradient CTA card
// ─────────────────────────────────────────────────────────────────────────────

class _GradientCTA extends StatelessWidget {
  final Gradient gradient;
  final String eyebrow;
  final String title;
  final String subtitle;
  final String actionText;
  final IconData backgroundIcon;
  final VoidCallback onTap;

  const _GradientCTA({
    required this.gradient,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.actionText,
    required this.backgroundIcon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  eyebrow,
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    color: Colors.white70,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  title,
                  style: GoogleFonts.fraunces(
                    fontSize: 20,
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  style: GoogleFonts.inter(
                      fontSize: 13, color: Colors.white70, height: 1.4),
                ),
                const SizedBox(height: 16),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(25),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: Colors.white.withAlpha(60)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        actionText,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 5),
                      const Icon(Icons.arrow_forward_rounded,
                          size: 13, color: Colors.white),
                    ],
                  ),
                ),
              ],
            ),
            Positioned(
              right: -14,
              bottom: -14,
              child: Icon(backgroundIcon,
                  size: 90, color: Colors.white.withAlpha(22)),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Test reminder banner (live/upcoming)
// ─────────────────────────────────────────────────────────────────────────────

// ─────────────────────────────────────────────────────────────────────────────
// Your Ranking card — compact, shows only the logged-in student's stats
// ─────────────────────────────────────────────────────────────────────────────

// Retained only for compatibility with older hot-reload sessions. It is no
// longer mounted anywhere on the dashboard.
// ignore: unused_element
class _YourRankingCard extends StatelessWidget {
  /// 1-based rank position, or null if not ranked yet.
  final int? rank;
  final num points;
  final bool isPremium;
  final VoidCallback onViewAll;

  const _YourRankingCard({
    required this.rank,
    required this.points,
    required this.isPremium,
    required this.onViewAll,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.slate200),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withAlpha(8),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Header row ────────────────────────────────────────────────
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFFFDE68A),
                    width: 1,
                  ),
                ),
                child: const Center(
                  child: Text('🏆', style: TextStyle(fontSize: 17)),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'Your Ranking',
                style: GoogleFonts.fraunces(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: AppColors.navy,
                ),
              ),
              const Spacer(),
              // View All button — subtle, with lock for Free users
              GestureDetector(
                onTap: onViewAll,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.blue.withAlpha(12),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'View All',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.blue,
                        ),
                      ),
                      const SizedBox(width: 4),
                      isPremium
                          ? const Icon(Icons.arrow_outward_rounded,
                              size: 13, color: AppColors.blue)
                          : const Icon(Icons.lock_rounded,
                              size: 12, color: AppColors.violet),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),
          const Divider(height: 1, color: AppColors.slate100),
          const SizedBox(height: 16),

          // ── Rank + Points row ──────────────────────────────────────────
          Row(
            children: [
              // Rank
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'RANK',
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.5,
                        color: AppColors.slate400,
                      ),
                    ),
                    const SizedBox(height: 6),
                    rank != null
                        ? RichText(
                            text: TextSpan(
                              children: [
                                TextSpan(
                                  text: '#',
                                  style: GoogleFonts.fraunces(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.blue,
                                  ),
                                ),
                                TextSpan(
                                  text: '$rank',
                                  style: GoogleFonts.fraunces(
                                    fontSize: 32,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navy,
                                    letterSpacing: -1,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Not Ranked',
                                style: GoogleFonts.fraunces(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.slate400,
                                ),
                              ),
                              Text(
                                'Yet',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: AppColors.slate400,
                                ),
                              ),
                            ],
                          ),
                  ],
                ),
              ),

              // Vertical divider
              Container(
                width: 1,
                height: 56,
                color: AppColors.slate100,
                margin: const EdgeInsets.symmetric(horizontal: 20),
              ),

              // Points
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'POINTS',
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.5,
                        color: AppColors.slate400,
                      ),
                    ),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _formatPointValue(points),
                        style: GoogleFonts.fraunces(
                          fontSize: 32,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                          letterSpacing: -1,
                        ),
                      ),
                    ),
                    Text(
                      'total pts',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: AppColors.slate400,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
