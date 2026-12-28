import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/api/api_endpoints.dart';
import '../../../core/api/dio_client.dart';
import '../../../core/models/test_model.dart';
import '../../../core/theme/app_colors.dart';
import '../../auth/providers/auth_provider.dart';
import '../../common/widgets/app_drawer.dart';
import '../../common/widgets/shared_widgets.dart';
import '../providers/test_provider.dart';

bool _isLiveNow(TestModel t) {
  return isTestAvailableAt(t, DateTime.now().toUtc());
}

bool _isPast(TestModel t) {
  return hasTestWindowEndedAt(t, DateTime.now().toUtc());
}

class TestsListScreen extends ConsumerStatefulWidget {
  const TestsListScreen({super.key});

  @override
  ConsumerState<TestsListScreen> createState() => _TestsListScreenState();
}

class _TestsListScreenState extends ConsumerState<TestsListScreen> {
  List<TestModel> _items = [];
  bool _loading = true;
  bool _joinedContest = false;
  String? _classLevel; // set from user profile for students

  @override
  void initState() {
    super.initState();
    final user = ref.read(authProvider).user;
    // Auto-scope to student's assigned class
    if (user != null && !user.isAdmin && user.classLevel != null) {
      _classLevel = user.classLevel;
    }
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final params = <String, dynamic>{};
      if (_classLevel != null) params['class_level'] = _classLevel;
      final user = ref.read(authProvider).user;

      Future<dynamic> loadResultHistory() async {
        if (user == null || user.isAdmin) return null;
        try {
          final resultResponse = await dioClient.get(
            ApiEndpoints.myTestResults,
            queryParameters: const {'limit': 100},
          );
          return resultResponse.data;
        } catch (_) {
          // The catalogue still works when connected to an older backend.
          return null;
        }
      }

      final responses = await Future.wait<dynamic>([
        dioClient
            .get(
              ApiEndpoints.tests,
              queryParameters: params.isNotEmpty ? params : null,
            )
            .then((response) => response.data),
        loadResultHistory(),
        user == null || user.isAdmin
            ? Future.value(null)
            : dioClient
                .get(ApiEndpoints.dedicationStatus)
                .then((response) => response.data)
                .catchError((_) => null),
      ]);
      final catalogueData = responses[0];
      final historyData = responses[1];
      final dedicationData = responses[2];
      final banner = dedicationData is Map && dedicationData['banner'] is Map
          ? Map<String, dynamic>.from(dedicationData['banner'] as Map)
          : const <String, dynamic>{};
      final contestState = banner['state']?.toString();
      final joinedContest =
          contestState == 'active' || contestState == 'joined_upcoming';
      final catalogue = catalogueData is Map
          ? catalogueData['items'] as List? ?? const []
          : const [];
      final resultHistory = historyData is Map
          ? historyData['items'] as List? ?? const []
          : const [];
      final list = mergeTestCatalogueWithResults(catalogue, resultHistory)
          // Old league-only tests must not create a second contest card. New
          // normal tests are practice/final and remain visible as usual.
          .where((item) =>
              item['legacy_league_test'] != true &&
              item['test_type'] != 'mock' &&
              item['test_type'] != 'dedication')
          .map(TestModel.fromJson)
          .toList();
      if (mounted) {
        setState(() {
          _items = joinedContest ? const [] : list;
          _joinedContest = joinedContest;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showToast(context, formatApiError(e), isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final completedTestIds = ref.watch(completedTestIdsProvider);
    // Joined students take this same normal test from the league screen.
    final normalTests = _items.toList();
    final completed = normalTests
        .where((test) => hasSubmittedTestResult(test, completedTestIds))
        .toList()
      ..sort(
          (a, b) => (b.mySubmittedAt ?? '').compareTo(a.mySubmittedAt ?? ''));
    final available = normalTests
        .where((test) => !hasSubmittedTestResult(test, completedTestIds))
        .toList();

    return MainScaffold(
      title: 'Tests & Consistency League',
      showBack: true,
      parentRoute: '/dashboard',
      body: _loading
          ? const LoadingIndicator()
          : RefreshIndicator(
              onRefresh: _load,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('ASSESSMENTS',
                        style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 2,
                            color: AppColors.blue)),
                    const SizedBox(height: 4),
                    Text('Normal tests & Consistency League',
                        style: GoogleFonts.fraunces(
                            fontSize: 28,
                            fontWeight: FontWeight.w600,
                            color: AppColors.navy)),
                    const SizedBox(height: 4),
                    Text(
                      'Everyone takes the same published daily test. Joined students access it inside Consistency League.',
                      style: GoogleFonts.inter(
                          fontSize: 13, color: AppColors.slate500),
                    ),
                    const SizedBox(height: 16),
                    const _ConsistencyLeagueEntryCard(),
                    const SizedBox(height: 22),
                    if (_joinedContest) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF5F3FF),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFDDD6FE)),
                        ),
                        child: Text(
                          'You joined the contest. Your daily test and Start Test button are inside Consistency League.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                              fontSize: 12.5,
                              height: 1.4,
                              color: AppColors.slate600),
                        ),
                      ),
                    ] else if (available.isEmpty && completed.isEmpty)
                      const EmptyState(
                        message: 'No tests published yet. Check back soon!',
                        icon: Icons.assignment_outlined,
                      )
                    else ...[
                      if (available.isNotEmpty) ...[
                        _sectionHeading('AVAILABLE TESTS'),
                        const SizedBox(height: 10),
                        ...available.map((t) => _TestCard(
                              test: t,
                              recentlyCompleted:
                                  completedTestIds.contains(t.id),
                            )),
                      ],
                      if (completed.isNotEmpty) ...[
                        if (available.isNotEmpty) const SizedBox(height: 8),
                        _sectionHeading('COMPLETED TESTS'),
                        const SizedBox(height: 4),
                        Text(
                          'Your submitted tests stay here so you can view the result at any time.',
                          style: GoogleFonts.inter(
                              fontSize: 12, color: AppColors.slate500),
                        ),
                        const SizedBox(height: 10),
                        ...completed.map((t) => _TestCard(
                              test: t,
                              recentlyCompleted:
                                  completedTestIds.contains(t.id),
                            )),
                      ],
                    ],
                  ],
                ),
              ),
            ),
    );
  }

  Widget _sectionHeading(String title) => Text(
        title,
        style: GoogleFonts.inter(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.8,
          color: AppColors.slate500,
        ),
      );
}

class _ConsistencyLeagueEntryCard extends StatelessWidget {
  const _ConsistencyLeagueEntryCard();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF111E55), Color(0xFF4338CA), Color(0xFF7C3AED)],
          ),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(28),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.local_fire_department_rounded,
                  color: Color(0xFFFBBF24)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('CONSISTENCY LEAGUE',
                      style: GoogleFonts.inter(
                          fontSize: 9,
                          letterSpacing: 1.25,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFFDE68A))),
                  const SizedBox(height: 3),
                  Text('View your current contest',
                      style: GoogleFonts.fraunces(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: Colors.white)),
                ],
              ),
            ),
            ElevatedButton(
              onPressed: () => context.push('/consistency-league'),
              style: ElevatedButton.styleFrom(
                elevation: 0,
                backgroundColor: const Color(0xFFFBBF24),
                foregroundColor: AppColors.navy,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(99)),
              ),
              child: const Text('View'),
            ),
          ],
        ),
      );
}

class _TestCard extends StatelessWidget {
  final TestModel test;
  final bool recentlyCompleted;

  const _TestCard({
    required this.test,
    this.recentlyCompleted = false,
  });

  @override
  Widget build(BuildContext context) {
    final live = _isLiveNow(test);
    final past = _isPast(test);
    final submitted = hasSubmittedTestResult(
      test,
      recentlyCompleted ? {test.id} : const <String>{},
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.slate200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: test.testType == 'final'
                      ? AppColors.violet
                      : AppColors.slate100,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  test.testType == 'final' ? 'FINAL TEST' : 'PRACTICE TEST',
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: test.testType == 'final'
                        ? Colors.white
                        : AppColors.navy,
                  ),
                ),
              ),
              if (test.premiumOnly) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.warning,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text('PREMIUM',
                      style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
                ),
              ],
              if (live && !submitted) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.success,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text('LIVE NOW',
                      style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
                ),
              ],
              if (submitted) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.success.withAlpha(24),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text('COMPLETED',
                      style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: AppColors.success)),
                ),
              ],
              const Spacer(),
              if (test.locked)
                const Icon(Icons.lock_outlined,
                    size: 18, color: AppColors.slate400),
            ],
          ),
          const SizedBox(height: 12),
          Text(test.title,
              style: GoogleFonts.fraunces(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: AppColors.navy)),
          if (test.description.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(test.description,
                style:
                    GoogleFonts.inter(fontSize: 13, color: AppColors.slate500)),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 16,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.calendar_today_outlined,
                      size: 14, color: AppColors.blue),
                  const SizedBox(width: 6),
                  Text(test.scheduledDate,
                      style: GoogleFonts.inter(
                          fontSize: 12, color: AppColors.slate600)),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.access_time_outlined,
                      size: 14, color: AppColors.blue),
                  const SizedBox(width: 6),
                  Text(
                      '${test.startTime}–${test.endDate.isNotEmpty ? test.endDate : test.scheduledDate} ${test.endTime} IST',
                      style: GoogleFonts.inter(
                          fontSize: 12, color: AppColors.slate600)),
                ],
              ),
              Text('Class ${test.classLevel}',
                  style: GoogleFonts.inter(
                      fontSize: 12, color: AppColors.slate600)),
              Text('${test.questionIds.length} qns',
                  style: GoogleFonts.inter(
                      fontSize: 12, color: AppColors.slate600)),
            ],
          ),
          if (test.unlockScoreRequired != null && test.locked) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.warning.withAlpha(20),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.warning.withAlpha(60)),
              ),
              child: Text(
                'Requires ≥ ${test.unlockScoreRequired}% on prerequisite test.',
                style:
                    GoogleFonts.inter(fontSize: 12, color: AppColors.warning),
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Divider(height: 1, color: AppColors.slate200),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (submitted) ...[
                Row(
                  children: [
                    Text(test.myScore != null ? 'Your score: ' : 'Result ready',
                        style: GoogleFonts.inter(
                            fontSize: 13, color: AppColors.slate500)),
                    if (test.myScore != null)
                      Text('${test.myScore}',
                          style: GoogleFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy)),
                  ],
                ),
                OutlinedButton(
                  onPressed: () => context.push('/tests/${test.id}/result'),
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(99)),
                    side: const BorderSide(color: AppColors.slate200),
                  ),
                  child: Text('View result',
                      style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.navy)),
                ),
              ] else if (test.locked) ...[
                Text('Locked',
                    style: GoogleFonts.inter(
                        fontSize: 13,
                        fontStyle: FontStyle.italic,
                        color: AppColors.slate400)),
              ] else if (live) ...[
                ElevatedButton(
                  onPressed: () => context.push('/tests/${test.id}/live'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.violet,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(99)),
                  ),
                  child: Row(
                    children: [
                      Text('Start now',
                          style: GoogleFonts.inter(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                      const SizedBox(width: 4),
                      const Icon(Icons.arrow_forward, size: 14),
                    ],
                  ),
                ),
              ] else if (past) ...[
                Text('Window ended',
                    style: GoogleFonts.inter(
                        fontSize: 13,
                        fontStyle: FontStyle.italic,
                        color: AppColors.slate400)),
              ] else ...[
                Text('Opens ${test.scheduledDate} · ${test.startTime} IST',
                    style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: AppColors.blue)),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
