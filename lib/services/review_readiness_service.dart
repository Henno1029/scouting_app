import '../utils/app_dates.dart';
import 'activity_progress_service.dart';
import 'advancement_service.dart';
import 'position_service.dart';
import 'rank_progress_service.dart';
import 'requirement_calculator.dart';
import 'scout_service.dart';

/// What a scout still needs before their next rank.
enum ReviewStep {
  /// Everything else is done: they need their Scoutmaster conference.
  conference('Ready for Scoutmaster conference'),

  /// The conference is done too: only the board of review is left.
  board('Ready for board of review'),

  /// One or two requirements left besides the conference and board.
  close('Almost ready');

  const ReviewStep(this.label);

  final String label;
}

/// One scout on the list.
class ReviewCandidate {
  const ReviewCandidate({
    required this.name,
    required this.patrol,
    required this.rank,
    required this.nextRank,
    required this.step,
    this.left = const [],
    this.note = '',
  });

  final String name;
  final String patrol;
  final String rank;
  final String nextRank;
  final ReviewStep step;

  /// Requirements still to do, besides the conference and board.
  final List<String> left;

  /// Anything a leader should know, such as what Star to Eagle also need.
  final String note;
}

/// Finds scouts who are ready, or nearly ready, for their Scoutmaster
/// conference and board of review.
class ReviewReadinessService {
  /// The Scoutmaster conference and board of review requirement numbers for
  /// each rank (requirements effective January 2024). The Scout rank has a
  /// conference but no board.
  static const Map<String, ({String conference, String? board})> reviewSteps = {
    'Scout': (conference: '7', board: null),
    'Tenderfoot': (conference: '10', board: '11'),
    'Second Class': (conference: '11', board: '12'),
    'First Class': (conference: '12', board: '13'),
  };

  /// How many other requirements still count as "almost ready".
  static const int closeEnough = 2;

  static bool _done(Set<String> completed, String id) {
    final number = RegExp(r'^\d+').stringMatch(id);
    return completed.contains(id) || completed.contains(number);
  }

  /// The step a scout is at, from their progress toward [progress.nextRank],
  /// or null if they have more than a couple of things left.
  static ReviewCandidate? check({
    required Map<String, String> scout,
    required ScoutProgress progress,
    required RankProgress rank,
  }) {
    final next = rank.nextRank;
    if (next == null) return null;
    final name = scout['name'] ?? '';
    final patrol = scout['patrol'] ?? '';
    final current = progress.rank;
    final steps = reviewSteps[next];

    if (steps != null) {
      final completed = progress.completed[next] ?? const <String>{};
      final left = rank.requirementsLeft
          .where((id) => id != steps.conference && id != steps.board)
          .toList();
      final ReviewStep step;
      if (left.isNotEmpty) {
        if (left.length > closeEnough) return null;
        step = ReviewStep.close;
      } else if (_done(completed, steps.conference) && steps.board != null) {
        step = ReviewStep.board;
      } else {
        step = ReviewStep.conference;
      }
      return ReviewCandidate(
        name: name,
        patrol: patrol,
        rank: current,
        nextRank: next,
        step: step,
        left: [
          for (final id in left)
            () {
              final summary = RankProgressService.summaryOf(next, id);
              return summary.isEmpty ? id : '$id $summary';
            }(),
        ],
        note: steps.board == null && step != ReviewStep.close
            ? 'The Scout rank has no board of review.'
            : '',
      );
    }

    // Star, Life and Eagle: badges, time in rank, a position and service.
    final left = <String>[
      if (rank.badgesEarned < rank.badgesNeeded)
        '${rank.badgesNeeded - rank.badgesEarned} more merit badge(s)',
      if (rank.eagleRequiredEarned < rank.eagleRequiredNeeded)
        '${rank.eagleRequiredNeeded - rank.eagleRequiredEarned} more '
            'Eagle-required badge(s)',
      if (rank.monthsInRankNeeded > 0 &&
          (rank.monthsInRank ?? 0) < rank.monthsInRankNeeded)
        '${rank.monthsInRankNeeded - (rank.monthsInRank ?? 0)} more month(s) '
            'active as $current',
      if (rank.positionMonthsNeeded > 0 &&
          (rank.positionMonths ?? 0) < rank.positionMonthsNeeded)
        '${rank.positionMonthsNeeded - (rank.positionMonths ?? 0)} more '
            'month(s) in a leadership position',
      if (rank.serviceHoursNeeded > 0 &&
          (rank.serviceHours ?? 0) < rank.serviceHoursNeeded)
        '${(rank.serviceHoursNeeded - (rank.serviceHours ?? 0)).toStringAsFixed(1)} '
            'more service hour(s)',
    ];
    if (left.length > closeEnough) return null;
    return ReviewCandidate(
      name: name,
      patrol: patrol,
      rank: current,
      nextRank: next,
      step: left.isEmpty ? ReviewStep.conference : ReviewStep.close,
      left: left,
      note: next == 'Eagle'
          ? 'Also check Scout spirit, the Eagle project and references.'
          : 'Also check Scout spirit.',
    );
  }

  /// Everyone on the roster who is ready or nearly ready, board first.
  static Future<List<ReviewCandidate>> load({DateTime? now}) async {
    final index = await AdvancementIndex.load();
    final log = await ActivityLog.load();
    final found = <ReviewCandidate>[];
    for (final scout in await ScoutService.load()) {
      final name = scout['name'] ?? '';
      if (name.isEmpty) continue;
      final memberId = scout['memberId'] ?? '';
      final progress = RequirementCalculator.fromIndex(
        index,
        name,
        scout['rank'] ?? '',
        memberId: memberId,
        log: log,
      );
      final rank = RankProgressService.compute(
        progress: progress,
        advancements: index.advancements(name, memberId: memberId),
        birthday: AppDates.parse(scout['birthday'] ?? ''),
        positions: await PositionService.load(scout),
        now: now,
      );
      final candidate = check(scout: scout, progress: progress, rank: rank);
      if (candidate != null) found.add(candidate);
    }
    const order = [ReviewStep.board, ReviewStep.conference, ReviewStep.close];
    found.sort((a, b) {
      final byStep = order.indexOf(a.step).compareTo(order.indexOf(b.step));
      if (byStep != 0) return byStep;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return found;
  }
}
