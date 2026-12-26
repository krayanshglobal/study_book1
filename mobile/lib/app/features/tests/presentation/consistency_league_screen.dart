import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/api/api_endpoints.dart';
import '../../../core/api/dio_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../common/widgets/app_drawer.dart';
import '../../common/widgets/shared_widgets.dart';

class ConsistencyLeagueScreen extends StatefulWidget {
  const ConsistencyLeagueScreen({super.key});

  @override
  State<ConsistencyLeagueScreen> createState() =>
      _ConsistencyLeagueScreenState();
}

class _ConsistencyLeagueScreenState extends State<ConsistencyLeagueScreen> {
  Map<String, dynamic>? _data;
  List<dynamic> _history = const [];
  bool _loading = true;
  bool _joining = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final responses = await Future.wait([
        dioClient.get(ApiEndpoints.dedicationStatus),
        dioClient.get(ApiEndpoints.dedicationHistory),
      ]);
      if (!mounted) return;
      setState(() {
        _data = Map<String, dynamic>.from(responses[0].data as Map);
        _history = (responses[1].data['items'] as List?) ?? const [];
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      showToast(context, formatApiError(error), isError: true);
    }
  }

  Future<void> _join() async {
    if (_joining) return;
    setState(() => _joining = true);
    try {
      await dioClient.post(ApiEndpoints.dedicationJoin);
      if (!mounted) return;
      showToast(context, 'You joined the Consistency League!');
      await _load();
    } catch (error) {
      if (!mounted) return;
      showToast(context, formatApiError(error), isError: true);
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasContest = _data?['current_contest'] is Map ||
        _data?['next_contest'] is Map ||
        _data?['poll'] is Map;
    return MainScaffold(
      title: 'Consistency League',
      showBack: true,
      parentRoute: '/tests',
      body: _loading
          ? const LoadingIndicator()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 40),
                children: [
                  if (hasContest) ...[
                    _challengeHeader(),
                    const SizedBox(height: 18),
                    _actionCard(),
                    const SizedBox(height: 22),
                  ] else ...[
                    _noContestCard(),
                    const SizedBox(height: 22),
                  ],
                  _rulesCard(),
                  if (_history.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Text(
                      'PARTICIPATION HISTORY',
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.8,
                        color: AppColors.slate500,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ..._history.map(_historyCard),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _noContestCard() {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.slate200),
      ),
      child: Column(
        children: [
          const Icon(Icons.event_busy_rounded,
              color: AppColors.slate500, size: 38),
          const SizedBox(height: 10),
          Text('No contest scheduled',
              style: GoogleFonts.fraunces(
                  fontSize: 21,
                  fontWeight: FontWeight.w600,
                  color: AppColors.navy)),
          const SizedBox(height: 6),
          Text(
            'A contest will appear here only after an admin creates it.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
                fontSize: 13, height: 1.4, color: AppColors.slate500),
          ),
        ],
      ),
    );
  }

  Widget _challengeHeader() {
    final banner = Map<String, dynamic>.from(
      (_data?['banner'] as Map?) ?? const {},
    );
    final state = banner['state']?.toString() ?? 'no_contest';
    final active = state == 'active' || state == 'completed';
    final upcoming = banner['upcoming'] is Map
        ? Map<String, dynamic>.from(banner['upcoming'] as Map)
        : null;
    const challengeLabel = 'LAST PARTICIPANT STANDING';
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: active
              ? const [Color(0xFF065F46), Color(0xFF059669), Color(0xFF10B981)]
              : const [Color(0xFF991B1B), Color(0xFFDC2626), Color(0xFFEF4444)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4338CA).withAlpha(48),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(28),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(Icons.local_fire_department_rounded,
                    color: Color(0xFFFBBF24), size: 29),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(challengeLabel,
                        style: GoogleFonts.inter(
                            fontSize: 9,
                            letterSpacing: 1.35,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFFFDE68A))),
                    Text(
                      banner['title']?.toString() ?? 'Consistency League',
                      style: GoogleFonts.fraunces(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _statusPill(
              banner['status_label']?.toString() ?? 'Not Joined', active),
          const SizedBox(height: 12),
          Text(
            banner['message']?.toString() ?? '',
            style: GoogleFonts.inter(
                fontSize: 13, height: 1.45, color: Colors.white.withAlpha(225)),
          ),
          if (active) ...[
            const SizedBox(height: 16),
            _metric('CURRENT STREAK', _streakLabel(banner['streak_days'])),
          ],
          if (banner['maintaining_percentage'] != null) ...[
            const SizedBox(height: 16),
            _metric('STUDENTS MAINTAINING STREAK',
                '${banner['maintaining_percentage']}%'),
          ],
          if (upcoming != null) ...[
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: Colors.white.withAlpha(30),
                  borderRadius: BorderRadius.circular(12)),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('COMING SOON',
                        style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.4,
                            color: const Color(0xFFFDE68A))),
                    const SizedBox(height: 3),
                    Text(
                        upcoming['message']?.toString() ??
                            'Next contest coming soon',
                        style: GoogleFonts.inter(
                            fontSize: 12, color: Colors.white)),
                  ]),
            ),
          ],
        ],
      ),
    );
  }

  Widget _actionCard() {
    final banner = Map<String, dynamic>.from(
      (_data?['banner'] as Map?) ?? const {},
    );
    final state = banner['state']?.toString() ?? 'registration_closed';
    String title;
    String description;
    Widget? action;

    final upcoming = banner['upcoming'] is Map
        ? Map<String, dynamic>.from(banner['upcoming'] as Map)
        : null;
    final canJoinNext = upcoming?['registration_open'] == true;
    final joinedNext = upcoming?['joined'] == true;

    if (state == 'registration_open') {
      title = 'Registration is open';
      description = banner['message']?.toString() ??
          'Join during the registration window set by the admin.';
      action = _primaryButton(
        _joining ? 'Joining…' : 'Join Now',
        _joining ? null : _join,
      );
    } else if (state == 'active') {
      title = 'Your streak is active';
      description =
          'Continue your normal daily tests or practice. No separate league test is required.';
      action =
          _primaryButton('Open Normal Tests', () => context.push('/tests'));
    } else if (state == 'eliminated') {
      title = 'Streak Broken';
      description = banner['message']?.toString() ??
          'You must wait for the next contest.';
      action = joinedNext
          ? _primaryButton('Joined Next Contest', null)
          : canJoinNext
              ? _primaryButton(
                  _joining ? 'Joining…' : 'Join Next Contest',
                  _joining ? null : _join,
                )
              : _primaryButton('Wait for Next Contest', null);
    } else if (state == 'not_joined') {
      title = 'Not in the current contest';
      description = banner['message']?.toString() ??
          'This contest has started. You must wait for the next contest.';
      action = joinedNext
          ? _primaryButton('Joined Next Contest', null)
          : canJoinNext
              ? _primaryButton(
                  _joining ? 'Joining…' : 'Join Next Contest',
                  _joining ? null : _join,
                )
              : _primaryButton('Wait for Next Contest', null);
    } else if (state == 'completed') {
      title = 'Contest completed';
      description =
          'This contest has finished. Check here for the next contest.';
      action = joinedNext
          ? _primaryButton('Joined Next Contest', null)
          : canJoinNext
              ? _primaryButton(
                  _joining ? 'Joining…' : 'Join Next Contest',
                  _joining ? null : _join,
                )
              : _primaryButton('Wait for Next Contest', null);
    } else if (state == 'joined_upcoming') {
      title = 'You joined the next contest';
      description =
          banner['message']?.toString() ?? 'Your next contest is coming soon.';
      action = _primaryButton('Coming Soon', null);
    } else if (state == 'coming_soon') {
      title = 'Next contest coming soon';
      description = banner['message']?.toString() ??
          'Registration will be announced here.';
      action = _primaryButton('Coming Soon', null);
    } else {
      title = 'Registration Closed';
      description = banner['message']?.toString() ??
          'Registration is currently closed. Check the admin-defined window.';
      action = _primaryButton('Registration Closed', null);
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.slate200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.event_available_rounded, color: AppColors.blue),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title,
                    style: GoogleFonts.fraunces(
                        fontSize: 19,
                        fontWeight: FontWeight.w600,
                        color: AppColors.navy)),
              ),
              if (state == 'active')
                _smallPill('In Current Contest', AppColors.success),
            ],
          ),
          const SizedBox(height: 8),
          Text(description,
              style: GoogleFonts.inter(
                  fontSize: 13, height: 1.45, color: AppColors.slate500)),
          const SizedBox(height: 15),
          SizedBox(width: double.infinity, child: action),
        ],
      ),
    );
  }

  Widget _rulesCard() => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBEB),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFFDE68A)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('How it works',
                style: GoogleFonts.fraunces(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: AppColors.navy)),
            const SizedBox(height: 10),
            _rule(
                'The contest uses your existing normal daily activity. There is no separate league test.'),
            _rule('Keep activity on consecutive days to grow your streak.'),
            _rule(
                'If your streak breaks, you are out and must wait for the next contest.'),
            _rule(
                'The contest continues while students maintain their streak.'),
          ],
        ),
      );

  Widget _historyCard(dynamic raw) {
    final item = Map<String, dynamic>.from(raw as Map);
    final status = item['status']?.toString() ?? '';
    final label = status == 'active'
        ? 'Participating'
        : status == 'disqualified'
            ? 'Streak Broken'
            : 'Completed';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppColors.slate200),
      ),
      child: Row(
        children: [
          const Icon(Icons.calendar_month_outlined, color: AppColors.violet),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item['contest_title']?.toString() ?? 'Consistency League',
                    style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy)),
                Text(
                  '${item['join_date'] ?? ''} • ${item['completed_participation_days'] ?? 0} active days',
                  style: GoogleFonts.inter(
                      fontSize: 12, color: AppColors.slate500),
                ),
              ],
            ),
          ),
          _smallPill(label,
              status == 'disqualified' ? AppColors.error : AppColors.success),
        ],
      ),
    );
  }

  Widget _primaryButton(String label, VoidCallback? onPressed) =>
      ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.navy,
          disabledBackgroundColor: AppColors.slate200,
          disabledForegroundColor: AppColors.slate500,
          padding: const EdgeInsets.symmetric(vertical: 13),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Text(label,
            style:
                GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700)),
      );

  String _streakLabel(dynamic value) {
    final days = (value as num?)?.toInt() ?? 0;
    return '$days-day streak';
  }

  Widget _metric(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: GoogleFonts.inter(
                  fontSize: 7.5,
                  letterSpacing: .65,
                  color: Colors.white.withAlpha(150))),
          const SizedBox(height: 2),
          Text(value,
              style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.white)),
        ],
      );

  Widget _statusPill(String text, bool active) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: Colors.white.withAlpha(45)),
        ),
        child: Text(text,
            style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: active
                    ? const Color(0xFF166534)
                    : const Color(0xFF991B1B))),
      );

  Widget _smallPill(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: color.withAlpha(22),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(text,
            style: GoogleFonts.inter(
                fontSize: 9, fontWeight: FontWeight.w700, color: color)),
      );

  Widget _rule(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child:
                  Icon(Icons.check_circle, size: 15, color: Color(0xFFD97706)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text,
                  style: GoogleFonts.inter(
                      fontSize: 12.5, height: 1.35, color: AppColors.slate600)),
            ),
          ],
        ),
      );
}
