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

  void _takeTodayTest(Map<String, dynamic> banner) {
    final ids = banner['today_test_ids'];
    if (ids is List && ids.isNotEmpty) {
      context.push('/tests/${ids.first}/live').then((_) => _load());
    }
  }

  @override
  Widget build(BuildContext context) {
    return MainScaffold(
      title: 'Consistency League',
      body: _loading
          ? const LoadingIndicator()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 40),
                children: [
                  _challengeHeader(),
                  const SizedBox(height: 18),
                  _actionCard(),
                  const SizedBox(height: 22),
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

  Widget _challengeHeader() {
    final banner = Map<String, dynamic>.from(
      (_data?['banner'] as Map?) ?? const {},
    );
    final percentage =
        (banner['dedication_percentage'] as num? ?? 0).toDouble();
    final active = banner['state'] == 'active';
    final monthLabel = banner['challenge_month_label']?.toString().trim();
    final challengeLabel = monthLabel == null || monthLabel.isEmpty
        ? 'MONTHLY PARTICIPATION CHALLENGE'
        : '${monthLabel.toUpperCase()} CHALLENGE';
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF101D52), Color(0xFF4338CA), Color(0xFF7C3AED)],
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
          _statusPill(banner['status_label']?.toString() ?? 'Not Joined'),
          const SizedBox(height: 12),
          Text(
            banner['message']?.toString() ?? '',
            style: GoogleFonts.inter(
                fontSize: 13, height: 1.45, color: Colors.white.withAlpha(225)),
          ),
          if (active) ...[
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                minHeight: 8,
                value: (percentage / 100).clamp(0.0, 1.0),
                color: const Color(0xFFFBBF24),
                backgroundColor: Colors.white.withAlpha(34),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                _metric('PARTICIPATION', '${percentage.toStringAsFixed(1)}%'),
                _metric(
                    'PERSONAL STREAK', '${banner['streak_days'] ?? 0} days'),
                _metric('REMAINING', '${banner['remaining_days'] ?? 0} days'),
              ],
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
    final todayStatus = banner['today_status']?.toString() ?? 'not_joined';
    String title;
    String description;
    Widget? action;

    if (state == 'registration_open') {
      title = 'Registration is open';
      description = banner['message']?.toString() ??
          'Join during the registration window set by the admin.';
      action = _primaryButton(
        _joining ? 'Joining…' : 'Join Now',
        _joining ? null : _join,
      );
    } else if (state == 'active') {
      title = todayStatus == 'completed'
          ? "Today's Test Completed"
          : todayStatus == 'no_test'
              ? 'No Test Today'
              : "Today's Test Pending";
      description = todayStatus == 'completed'
          ? 'Your attendance and attempts are recorded for today.'
          : todayStatus == 'no_test'
              ? 'No test is available today, so your streak remains safe.'
              : 'Attempt at least 50% of today\'s available questions.';
      action = todayStatus == 'completed' || todayStatus == 'no_test'
          ? _primaryButton(
              todayStatus == 'completed' ? 'Completed' : 'No Test Today', null)
          : _primaryButton(
              "Take Today's Test",
              banner['today_action_enabled'] == true
                  ? () => _takeTodayTest(banner)
                  : null,
            );
    } else if (state == 'disqualified') {
      title = 'Streak Broken';
      description = banner['message']?.toString() ??
          'You can participate again during next month\'s registration window.';
      action = _primaryButton('Join Next Month', null);
    } else if (state == 'completed') {
      title = 'Consistency League Completed';
      description = 'You successfully completed this participation cycle.';
      action = _primaryButton('Completed', null);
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
                _smallPill('Already Participating', AppColors.success),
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
                'Your cycle runs from your joining date to the corresponding date next month.'),
            _rule(
                'Attempt at least 50% of every day\'s available questions; accuracy does not affect eligibility.'),
            _rule(
                'A missed required day or less than 50% participation breaks the streak.'),
            _rule('Days without a test never break your streak.'),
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
                Text(item['month_key']?.toString() ?? 'Monthly challenge',
                    style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy)),
                Text(
                  '${item['join_date'] ?? ''} • ${(item['dedication_percentage'] as num? ?? 0).toStringAsFixed(1)}%',
                  style: GoogleFonts.inter(
                      fontSize: 12, color: AppColors.slate500),
                ),
              ],
            ),
          ),
          _smallPill(label,
              status == 'disqualified' ? AppColors.warning : AppColors.success),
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

  Widget _metric(String label, String value) => Expanded(
        child: Column(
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
        ),
      );

  Widget _statusPill(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(28),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: Colors.white.withAlpha(45)),
        ),
        child: Text(text,
            style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Colors.white)),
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
