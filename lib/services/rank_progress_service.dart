import '../data/rank_requirements.dart';
import '../utils/app_dates.dart';
import 'advancement_service.dart';
import 'position_service.dart';
import 'requirement_calculator.dart';

/// One Eagle-required merit badge slot, and the badge that filled it if any.
class EagleSlot {
  final List<String> options;
  final String? earnedWith;

  const EagleSlot(this.options, this.earnedWith);

  bool get done => earnedWith != null;
  String get label => options.join(' or ');
}

/// How far a scout is toward their next rank and Eagle.
class RankProgress {
  /// The rank after the current one, or null for an Eagle Scout.
  final String? nextRank;

  /// Requirements done and needed, for the ranks through First Class.
  final int requirementsDone;
  final int requirementsTotal;
  final List<String> requirementsLeft;

  /// Merit badges toward Star, Life or Eagle.
  final int badgesEarned;
  final int badgesNeeded;
  final int eagleRequiredEarned;
  final int eagleRequiredNeeded;

  final List<EagleSlot> eagleSlots;
  final int? age;

  /// The 18th birthday, by which Eagle must be finished.
  final DateTime? eagleDeadline;

  /// For Star, Life and Eagle: months active in the current rank, and
  /// months in a leadership position since earning it, against what the
  /// next rank needs. Null when the rank's date isn't known.
  final int? monthsInRank;
  final int monthsInRankNeeded;
  final int? positionMonths;
  final int positionMonthsNeeded;

  /// Service hours logged since earning the current rank, for Star and
  /// Life, and the hours needed.
  final double? serviceHours;
  final double serviceHoursNeeded;

  const RankProgress({
    this.nextRank,
    this.requirementsDone = 0,
    this.requirementsTotal = 0,
    this.requirementsLeft = const [],
    this.badgesEarned = 0,
    this.badgesNeeded = 0,
    this.eagleRequiredEarned = 0,
    this.eagleRequiredNeeded = 0,
    this.eagleSlots = const [],
    this.age,
    this.eagleDeadline,
    this.monthsInRank,
    this.monthsInRankNeeded = 0,
    this.positionMonths,
    this.positionMonthsNeeded = 0,
    this.serviceHours,
    this.serviceHoursNeeded = 0,
  });

  bool get countsRequirements => requirementsTotal > 0;

  /// 0 to 1, for a progress bar.
  double get fraction {
    if (countsRequirements) return requirementsDone / requirementsTotal;
    if (badgesNeeded == 0) return 1;
    final badges = (badgesEarned / badgesNeeded).clamp(0.0, 1.0);
    final required = eagleRequiredNeeded == 0
        ? 1.0
        : (eagleRequiredEarned / eagleRequiredNeeded).clamp(0.0, 1.0);
    final parts = [badges, required];
    double share(num have, num need) =>
        need == 0 ? 1.0 : (have / need).clamp(0.0, 1.0).toDouble();
    if (monthsInRankNeeded > 0) {
      parts.add(share(monthsInRank ?? 0, monthsInRankNeeded));
    }
    if (positionMonthsNeeded > 0) {
      parts.add(share(positionMonths ?? 0, positionMonthsNeeded));
    }
    if (serviceHoursNeeded > 0) {
      parts.add(share(serviceHours ?? 0, serviceHoursNeeded));
    }
    return parts.reduce((a, b) => a + b) / parts.length;
  }
}

class RankProgressService {
  static String _normalize(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');

  static RankProgress compute({
    required ScoutProgress progress,
    required List<AdvancementEntry> advancements,
    DateTime? birthday,
    DateTime? now,
    List<PositionTerm> positions = const [],
  }) {
    final today = now ?? DateTime.now();
    final earnedBadges = advancements
        .where((entry) => entry.isMeritBadge)
        .map((entry) => entry.displayTitle)
        .toSet();
    final earnedKeys = {
      for (final badge in earnedBadges) _normalize(badge): badge,
    };

    final slots = [
      for (final options in eagleRequiredBadges)
        EagleSlot(
          options,
          options
              .map((option) => earnedKeys[_normalize(option)])
              .firstWhere((badge) => badge != null, orElse: () => null),
        ),
    ];
    final eagleRequiredEarned = slots.where((slot) => slot.done).length;

    final order = AdvancementService.rankOrder;
    final rankIndex = order.indexOf(progress.rank);
    final next = rankIndex + 1 < order.length ? order[rankIndex + 1] : null;

    var done = 0;
    var total = 0;
    final left = <String>[];
    final ids = next == null ? null : allRankRequirementIds[next];
    if (ids != null) {
      final completed = progress.completed[next] ?? const <String>{};
      for (final id in ids) {
        final number = RegExp(r'^\d+').stringMatch(id);
        if (completed.contains(id) || completed.contains(number)) {
          done++;
        } else {
          left.add(id);
        }
      }
      total = ids.length;
    }
    final badgeGoal = next == null ? null : meritBadgesForRank[next];

    // Star, Life and Eagle also need time active in the current rank and
    // time in a position of responsibility while holding it.
    final tenure = next == null ? null : _tenureFor[next];
    final rankDate = progress.rankDates[progress.rank];
    final service = next == null ? null : progress.logged['$next 4'];
    final serviceNeeded = next == 'Star' || next == 'Life' ? 6.0 : 0.0;
    return RankProgress(
      monthsInRank: tenure == null || rankDate == null
          ? null
          : PositionService.monthsServed(
              [PositionTerm(title: '', start: rankDate)],
              rankDate,
              today,
            ),
      monthsInRankNeeded: tenure ?? 0,
      positionMonths: tenure == null
          ? null
          : PositionService.monthsServed(
              positions,
              rankDate ?? DateTime(1900),
              today,
            ),
      positionMonthsNeeded: tenure ?? 0,
      serviceHours: serviceNeeded == 0 ? null : service?.amount ?? 0,
      serviceHoursNeeded: serviceNeeded,
      nextRank: next,
      requirementsDone: done,
      requirementsTotal: total,
      requirementsLeft: left,
      badgesEarned: earnedBadges.length,
      badgesNeeded: badgeGoal?.total ?? 0,
      eagleRequiredEarned: eagleRequiredEarned,
      eagleRequiredNeeded: badgeGoal?.eagleRequired ?? 0,
      eagleSlots: slots,
      age: birthday == null ? null : AppDates.ageOn(birthday, today),
      eagleDeadline: birthday == null
          ? null
          : DateTime(birthday.year + 18, birthday.month, birthday.day),
    );
  }

  /// Months needed both active in the rank below and in a position of
  /// responsibility: 4 for Star, 6 for Life and Eagle.
  static const Map<String, int> _tenureFor = {'Star': 4, 'Life': 6, 'Eagle': 6};

  /// A short description of [id] for [rank] from the catalog, if it has one.
  static String summaryOf(String rank, String id) {
    for (final requirement in rankRequirements) {
      if (requirement.rank == rank && requirement.id == id) {
        return requirement.summary;
      }
    }
    return '';
  }
}
