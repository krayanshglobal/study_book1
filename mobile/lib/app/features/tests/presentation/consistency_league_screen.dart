import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/api/api_endpoints.dart';
import '../../../core/api/dio_client.dart';
import '../../../core/models/test_model.dart';
import '../../../core/theme/app_colors.dart';
import '../../common/widgets/app_drawer.dart';
import '../../common/widgets/shared_widgets.dart';
import '../providers/test_provider.dart';

class ConsistencyLeagueScreen extends StatefulWidget {
  final String? initialTestId;

  const ConsistencyLeagueScreen({super.key, this.initialTestId});

  @override
  State<ConsistencyLeagueScreen> createState() =>
      _ConsistencyLeagueScreenState();
}

class _ConsistencyLeagueScreenState extends State<ConsistencyLeagueScreen> {
  Map<String, dynamic>? _data;
  List<dynamic> _history = const [];
  List<dynamic> _upcomingTests = const [];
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
        dioClient.get(ApiEndpoints.tests),
      ]);
      if (!mounted) return;
      setState(() {
        _data = Map<String, dynamic>.from(responses[0].data as Map);
        _history = (responses[1].data['items'] as List?) ?? const [];
        _upcomingTests = (responses[2].data['items'] as List?) ?? const [];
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
    final banner = (_data?['banner'] as Map?)?.cast<String, dynamic>();
    final state = banner?['state']?.toString() ?? 'no_contest';
    final showContest = state == 'active' ||
        state == 'not_joined' ||
        state == 'registration_open' ||
        state == 'joined_upcoming' ||
        state == 'coming_soon';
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
                  if (showContest) ...[
                    _contestInfoCard(),
                    if (state == 'active') ...[
                      const SizedBox(height: 18),
                      _performanceCard(),
                    ] else if (state == 'joined_upcoming') ...[
                      const SizedBox(height: 18),
                      _contestTestCard(),
                    ],
                    const SizedBox(height: 22),
                  ] else if (_history.isEmpty) ...[
                    _noContestCard(),
                    const SizedBox(height: 22),
                  ],
                  if (_history.isEmpty && !showContest) _rulesCard(),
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

  Map<String, dynamic> get _contest {
    final current = _data?['current_contest'];
    if (current is Map) return Map<String, dynamic>.from(current);
    final next = _data?['next_contest'];
    if (next is Map) return Map<String, dynamic>.from(next);
    return const {};
  }

  Widget _contestInfoCard() {
    final banner = Map<String, dynamic>.from(
      (_data?['banner'] as Map?) ?? const {},
    );
    final state = banner['state']?.toString() ?? 'no_contest';
    final contest = _contest;
    final prize = contest['prize']?.toString().trim();
    final canJoin = state == 'registration_open';
    final joinedUpcoming = state == 'joined_upcoming';
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF4C1D95), Color(0xFF7C3AED)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('CONSISTENCY CONTEST',
              style: GoogleFonts.inter(
                  fontSize: 9,
                  letterSpacing: 1.5,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFFFDE68A))),
          const SizedBox(height: 5),
          Text(contest['title']?.toString() ?? 'Consistency League',
              style: GoogleFonts.fraunces(
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                  color: Colors.white)),
          const SizedBox(height: 15),
          Row(children: [
            Expanded(
              child: _infoTile(
                  Icons.emoji_events_rounded,
                  'PRIZE',
                  (prize == null || prize.isEmpty)
                      ? 'Prize announced by admin'
                      : prize),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _infoTile(Icons.schedule_rounded, 'STARTS',
                  _contestStartLabel(contest)),
            ),
          ]),
          const SizedBox(height: 13),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _showHowItWorks,
                icon: const Icon(Icons.info_outline_rounded, size: 18),
                label: const Text('How It Works'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withAlpha(100)),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11)),
                ),
              ),
            ),
            if (canJoin || joinedUpcoming) ...[
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: canJoin && !_joining ? _join : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFBBF24),
                    foregroundColor: AppColors.navy,
                    disabledBackgroundColor: Colors.white.withAlpha(40),
                    disabledForegroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11)),
                  ),
                  child: Text(
                    joinedUpcoming
                        ? 'Joined'
                        : _joining
                            ? 'Joining...'
                            : 'Join Now',
                    style: GoogleFonts.inter(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ]),
        ],
      ),
    );
  }

  Widget _infoTile(IconData icon, String label, String value) => Container(
        constraints: const BoxConstraints(minHeight: 80),
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(26),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: const Color(0xFFFDE68A)),
          const SizedBox(height: 5),
          Text(label,
              style: GoogleFonts.inter(
                  fontSize: 8,
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.w700,
                  color: Colors.white70)),
          const SizedBox(height: 2),
          Text(value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                  fontSize: 11.5,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  color: Colors.white)),
        ]),
      );

  Widget _performanceCard() {
    final banner = Map<String, dynamic>.from(
      (_data?['banner'] as Map?) ?? const {},
    );
    final contest = _contest;
    final percentage = ((banner['maintaining_percentage'] as num?) ?? 0)
        .toDouble()
        .clamp(0, 100)
        .toDouble();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.slate200),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(contest['title']?.toString() ?? 'Consistency League',
                style: GoogleFonts.fraunces(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy)),
          ),
          _smallPill('Active', AppColors.success),
        ]),
        const SizedBox(height: 5),
        Text('Prize: ${contest['prize'] ?? 'Prize announced by admin'}',
            style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.violet)),
        const SizedBox(height: 15),
        Row(children: [
          Expanded(
            child: _detailBox(
                'MY PERFORMANCE',
                '${banner['streak_days'] ?? 0} day streak',
                Icons.local_fire_department_rounded,
                onTap: _showMyPerformance),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _detailBox('CONTEST DETAILS', _contestStartLabel(contest),
                Icons.calendar_month_rounded,
                onTap: _showContestDetails),
          ),
        ]),
        const SizedBox(height: 18),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('STUDENTS STILL ACTIVE',
              style: GoogleFonts.inter(
                  fontSize: 9,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w800,
                  color: AppColors.slate500)),
          Text('${percentage.toStringAsFixed(percentage % 1 == 0 ? 0 : 1)}%',
              style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppColors.success)),
        ]),
        const SizedBox(height: 7),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: percentage / 100,
            minHeight: 11,
            backgroundColor: AppColors.slate200,
            valueColor: const AlwaysStoppedAnimation<Color>(AppColors.success),
          ),
        ),
        const SizedBox(height: 16),
        _testActionPanel(),
      ]),
    );
  }

  Map<String, dynamic>? get _selectedTest {
    final tests = _upcomingTests
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    if (tests.isEmpty) return null;
    final requested = widget.initialTestId;
    if (requested != null && requested.isNotEmpty) {
      for (final test in tests) {
        if ((test['_id'] ?? test['id'])?.toString() == requested) return test;
      }
    }
    final now = DateTime.now().toUtc();
    for (final test in tests) {
      final model = TestModel.fromJson(test);
      if (isTestAvailableAt(model, now) &&
          !hasSubmittedTestResult(model, const <String>{})) {
        return test;
      }
    }
    for (final test in tests) {
      final model = TestModel.fromJson(test);
      if (!hasTestWindowEndedAt(model, now) &&
          !hasSubmittedTestResult(model, const <String>{})) {
        return test;
      }
    }
    return tests.first;
  }

  Widget _contestTestCard() => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.slate200),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('CONTEST TEST',
              style: GoogleFonts.inter(
                  fontSize: 9,
                  letterSpacing: 1.3,
                  fontWeight: FontWeight.w800,
                  color: AppColors.violet)),
          const SizedBox(height: 5),
          Text('Your published daily test',
              style: GoogleFonts.fraunces(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy)),
          const SizedBox(height: 14),
          _testActionPanel(),
        ]),
      );

  Widget _testActionPanel() {
    final raw = _selectedTest;
    if (raw == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.slate50,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(children: [
          const Icon(Icons.event_busy_outlined, color: AppColors.slate500),
          const SizedBox(width: 10),
          Expanded(
            child: Text('No published test is scheduled yet.',
                style: GoogleFonts.inter(
                    fontSize: 12.5, color: AppColors.slate600)),
          ),
        ]),
      );
    }

    final test = TestModel.fromJson(raw);
    final now = DateTime.now().toUtc();
    final live = isTestAvailableAt(test, now);
    final ended = hasTestWindowEndedAt(test, now);
    final submitted = hasSubmittedTestResult(test, const <String>{});
    final schedule = '${test.scheduledDate} • ${test.startTime} IST';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.assignment_outlined, color: AppColors.blue),
          const SizedBox(width: 10),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  submitted
                      ? 'COMPLETED TEST'
                      : live
                          ? 'LIVE TEST'
                          : 'PUBLISHED TEST',
                  style: GoogleFonts.inter(
                      fontSize: 8.5,
                      letterSpacing: 1,
                      fontWeight: FontWeight.w800,
                      color: submitted || live
                          ? AppColors.success
                          : AppColors.blue)),
              Text(test.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy)),
              const SizedBox(height: 3),
              Text(schedule,
                  style: GoogleFonts.inter(
                      fontSize: 11, color: AppColors.slate500)),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: submitted
                ? () => context.push('/tests/${test.id}/result')
                : live
                    ? () => context.push('/tests/${test.id}/live')
                    : null,
            icon: Icon(
                submitted
                    ? Icons.check_circle_outline_rounded
                    : live
                        ? Icons.play_arrow_rounded
                        : Icons.schedule_rounded,
                size: 18),
            label: Text(submitted
                ? 'View Result'
                : live
                    ? 'Start Test'
                    : ended
                        ? 'Test Window Ended'
                        : 'Starts $schedule'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.violet,
              foregroundColor: Colors.white,
              disabledBackgroundColor: AppColors.slate200,
              disabledForegroundColor: AppColors.slate500,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11)),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _detailBox(String label, String value, IconData icon,
          {VoidCallback? onTap}) =>
      InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          constraints: const BoxConstraints(minHeight: 84),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.slate50,
            borderRadius: BorderRadius.circular(13),
          ),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 20, color: AppColors.violet),
            const SizedBox(height: 7),
            Text(label,
                style: GoogleFonts.inter(
                    fontSize: 8,
                    letterSpacing: .9,
                    fontWeight: FontWeight.w800,
                    color: AppColors.slate500)),
            const SizedBox(height: 2),
            Text(value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy)),
          ]),
        ),
      );

  Map<String, dynamic>? get _currentParticipation {
    final contestId = _contest['_id']?.toString();
    for (final raw in _history) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      if (contestId != null && item['poll_id']?.toString() == contestId) {
        return item;
      }
    }
    for (final raw in _history) {
      if (raw is Map && raw['status']?.toString() == 'active') {
        return Map<String, dynamic>.from(raw);
      }
    }
    return null;
  }

  void _showMyPerformance() {
    final participation = _currentParticipation;
    final records = ((participation?['daily_history'] as List?) ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('My Performance',
                style: GoogleFonts.fraunces(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy)),
            const SizedBox(height: 4),
            Text(_contest['title']?.toString() ?? 'Consistency League',
                style:
                    GoogleFonts.inter(fontSize: 12, color: AppColors.slate500)),
            const SizedBox(height: 14),
            if (records.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No daily test activity recorded yet.'),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: records.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, index) => _performanceRow(records[index]),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _performanceRow(Map<String, dynamic> record) {
    final attended = record['attended'] == true;
    final date = record['date']?.toString() ?? '—';
    final percent = record['best_test_percent'];
    final score = percent == null
        ? '—'
        : '${(percent as num).toStringAsFixed(percent % 1 == 0 ? 0 : 1)}%';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(attended ? Icons.check_circle : Icons.cancel,
          color: attended ? AppColors.success : AppColors.error),
      title: Text(date,
          style: GoogleFonts.inter(
              fontWeight: FontWeight.w700, color: AppColors.navy)),
      subtitle: Text(attended ? 'Attended' : 'Not attended'),
      trailing: Text(score,
          style: GoogleFonts.inter(
              fontWeight: FontWeight.w800, color: AppColors.violet)),
    );
  }

  void _showContestDetails() {
    final stats = (_data?['contest_stats'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final rounds =
        (stats['rounds'] as List?)?.whereType<Map>().toList() ?? const <Map>[];
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Contest Details',
                style: GoogleFonts.fraunces(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy)),
            const SizedBox(height: 4),
            Text('Student retention after each daily test',
                style:
                    GoogleFonts.inter(fontSize: 12, color: AppColors.slate500)),
            const SizedBox(height: 14),
            if (rounds.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child:
                    Text('Retention details will appear after the first test.'),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: rounds.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, index) {
                    final row = Map<String, dynamic>.from(rounds[index]);
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(row['date']?.toString() ?? '—',
                          style: GoogleFonts.inter(
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy)),
                      subtitle: Text(
                          'Before test  ${row['before_percentage'] ?? 0}%'),
                      trailing: Text(
                          'After test  ${row['after_percentage'] ?? 0}%',
                          style: GoogleFonts.inter(
                              fontWeight: FontWeight.w800,
                              color: AppColors.violet)),
                    );
                  },
                ),
              ),
          ]),
        ),
      ),
    );
  }

  String _contestStartLabel(Map<String, dynamic> contest) {
    final date = contest['contest_start_date']?.toString();
    final time = contest['contest_start_time']?.toString();
    if (date == null || date.isEmpty) return 'Started by admin';
    final parsed = DateTime.tryParse(date);
    if (parsed == null) return '$date ${time ?? ''}'.trim();
    const months = [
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
    return '${parsed.day} ${months[parsed.month - 1]} ${parsed.year}${time == null || time.isEmpty ? '' : ', $time IST'}';
  }

  void _showHowItWorks() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: _rulesCard(),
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

  // Kept temporarily for compatibility with earlier contest layouts.
  // ignore: unused_element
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

  // Kept temporarily for compatibility with earlier contest layouts.
  // ignore: unused_element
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
                'Everyone uses the same published daily test. There is no separate league test.'),
            _rule(
                'A day is attended only after you submit the test and score at least 50%.'),
            _rule(
                'Missing a day or scoring below 50% removes you from the contest.'),
            _rule(
                'Removed students keep their attendance history and wait for the next contest.'),
          ],
        ),
      );

  Widget _historyCard(dynamic raw) {
    final item = Map<String, dynamic>.from(raw as Map);
    final status = item['status']?.toString() ?? '';
    final attended = ((item['daily_history'] as List?) ?? const [])
        .where((record) => record is Map && record['attended'] == true)
        .map((record) => Map<String, dynamic>.from(record as Map))
        .toList();
    final label = status == 'active'
        ? 'Participating'
        : status == 'disqualified'
            ? 'Removed'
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
                  '${_monthLabel(item['join_date'])} • ${attended.length} days attended',
                  style: GoogleFonts.inter(
                      fontSize: 12, color: AppColors.slate500),
                ),
                if (attended.isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: attended
                        .map((record) => _datePill(record['date']?.toString()))
                        .toList(),
                  ),
                ],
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

  String _monthLabel(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return 'Contest history';
    const months = [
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
      'December'
    ];
    return '${months[parsed.month - 1]} ${parsed.year}';
  }

  Widget _datePill(String? value) {
    final parsed = DateTime.tryParse(value ?? '');
    final label =
        parsed == null ? (value ?? '') : parsed.day.toString().padLeft(2, '0');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.violet.withAlpha(16),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(label,
          style: GoogleFonts.inter(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: AppColors.violet)),
    );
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
