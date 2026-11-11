import 'dart:math' as math;
import 'dart:typed_data';
import '../../models/clothes_item.dart';
import '../../models/outfit.dart';
import '../../models/recommendation_result.dart';
import 'color_harmony_service.dart';
import 'temperature_suitability.dart';

class _ScoredCandidate {
  final ClothesItem top;
  final ClothesItem bottom;
  final ClothesItem? outer;
  final double rawTotalScore;
  final int id0;
  final int id1;
  final int id2; // -1 when 2-item candidate

  const _ScoredCandidate({
    required this.top,
    required this.bottom,
    this.outer,
    required this.rawTotalScore,
    required this.id0,
    required this.id1,
    this.id2 = -1,
  });
}

class RecommendationEngine {
  final ColorHarmonyService _colorService;
  final TemperatureSuitabilityService _temperatureService;

  const RecommendationEngine({
    ColorHarmonyService colorService = colorHarmonyService,
    TemperatureSuitabilityService temperatureService =
        temperatureSuitabilityService,
  })  : _colorService = colorService,
        _temperatureService = temperatureService;

  static const Map<String, List<String>> _pairingCompatibility = {
    '상의': ['하의', '아우터'],
    '하의': ['상의', '아우터'],
    '아우터': ['상의', '하의'],
  };

  /// Sanitizes and canonicalizes closet items without mutating the caller's list:
  /// - Filters out non-positive `clothesId`
  /// - Deduplicates by `clothesId`
  /// - Sorts deterministically by `clothesId` ascending so caller input order never alters results.
  static List<ClothesItem> _sanitizeClosetItems(List<ClothesItem> rawItems) {
    final sortedCopy = List<ClothesItem>.from(rawItems)
      ..sort((a, b) => a.clothesId.compareTo(b.clothesId));

    final seenIds = <int>{};
    final result = <ClothesItem>[];
    for (final item in sortedCopy) {
      if (item.clothesId <= 0) continue;
      if (seenIds.add(item.clothesId)) {
        result.add(item);
      }
    }
    return result;
  }

  /// Converts a valid OOTD rating [1..5] to [0..100]: `(rating - 1) / 4 * 100`.
  static double? ratingToNormalizedScore(int rating) {
    if (rating < 1 || rating > 5) return null;
    return ((rating - 1) / 4.0) * 100.0;
  }

  /// Aggregates per-item preference scores [0..100] from local OOTD records in a single pass.
  /// - Ignores outfits with invalid ratings (<1 or >5) or empty items
  /// - Ignores clothing IDs not present in [closetItems] (deleted clothes)
  /// - Counts each outfit at most once per `clothesId`
  /// - Items with no valid history receive neutral `50.0`.
  Map<int, double> computeItemPreferenceScores({
    required List<ClothesItem> closetItems,
    required List<Outfit> outfits,
  }) {
    final validCloset = _sanitizeClosetItems(closetItems);
    final validIds = {for (final c in validCloset) c.clothesId};

    final sums = <int, double>{};
    final counts = <int, int>{};

    for (final outfit in outfits) {
      final score = ratingToNormalizedScore(outfit.rating);
      if (score == null) continue;
      if (outfit.items.isEmpty) continue;

      final seenInOutfit = <int>{};
      for (final outfitItem in outfit.items) {
        final cid = outfitItem.clothes.clothesId;
        if (!validIds.contains(cid)) continue;
        if (!seenInOutfit.add(cid)) continue;
        sums[cid] = (sums[cid] ?? 0.0) + score;
        counts[cid] = (counts[cid] ?? 0) + 1;
      }
    }

    final result = <int, double>{};
    for (final cid in validIds) {
      final count = counts[cid] ?? 0;
      if (count > 0) {
        result[cid] = (sums[cid]! / count).clamp(0.0, 100.0);
      } else {
        result[cid] = 50.0;
      }
    }
    return result;
  }

  static double _averagePreferenceScore(
    List<ClothesItem> items,
    Map<int, double> itemPreferences,
  ) {
    if (items.isEmpty) return 50.0;
    double sum = 0.0;
    for (final item in items) {
      sum += itemPreferences[item.clothesId] ?? 50.0;
    }
    return (sum / items.length).clamp(0.0, 100.0);
  }

  static int _compareScoredCandidates(_ScoredCandidate a, _ScoredCandidate b) {
    final diff = b.rawTotalScore - a.rawTotalScore;
    if (diff.abs() > 1e-9) {
      return diff > 0 ? 1 : -1;
    }
    final cmp0 = a.id0.compareTo(b.id0);
    if (cmp0 != 0) return cmp0;
    final cmp1 = a.id1.compareTo(b.id1);
    if (cmp1 != 0) return cmp1;
    if (a.id2 == -1 && b.id2 == -1) return 0;
    if (a.id2 == -1) return -1;
    if (b.id2 == -1) return 1;
    return a.id2.compareTo(b.id2);
  }

  static String _buildOutfitTitle({
    required String harmonyLabel,
    required ClothesItem top,
    required ClothesItem bottom,
    ClothesItem? outer,
  }) {
    final topName =
        (top.subCategory != null && top.subCategory!.trim().isNotEmpty)
            ? top.subCategory!.trim()
            : '상의';
    final bottomName =
        (bottom.subCategory != null && bottom.subCategory!.trim().isNotEmpty)
            ? bottom.subCategory!.trim()
            : '하의';
    if (outer != null) {
      final outerName =
          (outer.subCategory != null && outer.subCategory!.trim().isNotEmpty)
              ? outer.subCategory!.trim()
              : '아우터';
      return '$harmonyLabel • $outerName & $topName & $bottomName';
    }
    return '$harmonyLabel • $topName & $bottomName';
  }

  RecommendedOutfit _evaluateCandidateOutfit({
    required ClothesItem top,
    required ClothesItem bottom,
    ClothesItem? outer,
    required Map<int, double> itemPreferences,
    required double? effectiveTemp,
    required TemperatureSource effectiveSource,
  }) {
    final items = <ClothesItem>[
      top,
      bottom,
      if (outer != null) outer,
    ];

    final colorEval = _colorService.evaluateOutfit(items);
    final tempEval = _temperatureService.evaluateOutfit(
      items,
      temperature: effectiveTemp,
      source: effectiveSource,
      enforceOuterPolicy: true,
    );
    final userScore = _averagePreferenceScore(items, itemPreferences);

    final breakdown = ScoreBreakdown(
      weatherScore: tempEval.score,
      colorScore: colorEval.score,
      userScore: userScore,
    );

    final missingInfo = <String>[
      ...tempEval.missingInfo,
      ...colorEval.missingInfo,
    ];

    final reasons = <String>[
      colorEval.reason,
      tempEval.advice,
      if (userScore > 50.0)
        '과거 OOTD 높은 만족도 이력 반영 (${userScore.round()}점)'
      else if (userScore < 50.0)
        '과거 OOTD 만족도 이력 반영 (${userScore.round()}점)',
    ];

    final sortedIds = items.map((e) => e.clothesId).toList()..sort();

    return RecommendedOutfit(
      title: _buildOutfitTitle(
        harmonyLabel: colorEval.summaryLabel,
        top: top,
        bottom: bottom,
        outer: outer,
      ),
      matchScore: breakdown.matchScore,
      rawTotalScore: breakdown.rawTotalScore,
      breakdown: breakdown,
      colorHarmony: colorEval.reason,
      temperatureAdvice: tempEval.advice,
      reasons: List.unmodifiable(reasons),
      missingInfo: List.unmodifiable(missingInfo),
      temperatureSource: effectiveSource,
      top: top,
      bottom: bottom,
      outer: outer,
      sortedClothesIds: List.unmodifiable(sortedIds),
    );
  }

  /// Computes on-device Top [limit] (default 3) full outfits from [closetItems].
  /// Pure, deterministic function with zero DB/network/clock side effects.
  /// Precomputes per-item color/temperature and pairwise color scores once per call
  /// so exhaustive evaluation of 4,680+ candidates completes in <5ms while
  /// preserving 100% identical scores and rankings to brute-force evaluation.
  TodayRecommendationResult recommendToday({
    required List<ClothesItem> closetItems,
    List<Outfit> outfits = const [],
    double? temperature,
    TemperatureSource temperatureSource = TemperatureSource.freshWeather,
    int limit = 3,
  }) {
    if (temperature != null) {
      TemperatureSuitabilityService.validateFiniteTemperature(temperature);
    }

    final effectiveSource =
        temperature == null ? TemperatureSource.none : temperatureSource;
    final effectiveTemp =
        effectiveSource == TemperatureSource.none ? null : temperature;

    final sanitized = _sanitizeClosetItems(closetItems);
    final n = sanitized.length;

    final topIndices = <int>[];
    final bottomIndices = <int>[];
    final outerIndices = <int>[];

    for (int i = 0; i < n; i++) {
      final cat = sanitized[i].category.trim();
      if (cat == '상의') {
        topIndices.add(i);
      } else if (cat == '하의') {
        bottomIndices.add(i);
      } else if (cat == '아우터') {
        outerIndices.add(i);
      }
    }

    final missingCategories = <String>[
      if (topIndices.isEmpty) '상의',
      if (bottomIndices.isEmpty) '하의',
    ];

    if (missingCategories.isNotEmpty) {
      final missingStr = missingCategories.join('와 ');
      return TodayRecommendationResult(
        status: RecommendationStatus.insufficientCategories,
        outfits: const [],
        missingCategories: List.unmodifiable(missingCategories),
        warnings: const [],
        message: '추천을 위해 $missingStr가 각각 1벌 이상 필요합니다.',
        temperatureSource: effectiveSource,
        referenceTemperature: effectiveTemp,
        candidateCount: 0,
      );
    }

    final itemPreferences = computeItemPreferenceScores(
      closetItems: sanitized,
      outfits: outfits,
    );

    // Precompute per-item resolved colors, preference scores, and temperature scores
    final resolvedColors = List<ResolvedColor>.generate(
      n,
      (i) => _colorService.resolveItemColor(sanitized[i]),
      growable: false,
    );
    final itemPrefByIdx = Float64List(n);
    for (int i = 0; i < n; i++) {
      itemPrefByIdx[i] = itemPreferences[sanitized[i].clothesId] ?? 50.0;
    }

    final itemTempByIdx = Float64List(n);
    TemperatureBracket? activeBracket;
    if (effectiveTemp != null) {
      activeBracket = _temperatureService.classifyBracket(effectiveTemp);
      for (int i = 0; i < n; i++) {
        itemTempByIdx[i] =
            _temperatureService.evaluateItem(sanitized[i], effectiveTemp).score;
      }
    } else {
      for (int i = 0; i < n; i++) {
        itemTempByIdx[i] = 50.0;
      }
    }

    // Precompute symmetric pairwise color harmony scores for (i, j)
    final pairColorMatrix = Float64List(n * n);
    for (int i = 0; i < n; i++) {
      final ci = resolvedColors[i];
      for (int j = i + 1; j < n; j++) {
        final s = _colorService.evaluateResolvedPair(ci, resolvedColors[j]).score;
        pairColorMatrix[i * n + j] = s;
        pairColorMatrix[j * n + i] = s;
      }
    }

    double compute2ItemWeatherScore(int idxA, int idxB) {
      if (effectiveTemp == null) return 50.0;
      double score = (itemTempByIdx[idxA] + itemTempByIdx[idxB]) * 0.5;
      if (effectiveTemp < 17.0) {
        switch (activeBracket!) {
          case TemperatureBracket.cool:
            score = math.min(75.0, score - 15.0);
            break;
          case TemperatureBracket.chilly:
            score = math.min(65.0, score - 25.0);
            break;
          case TemperatureBracket.cold:
            score = math.min(50.0, score - 35.0);
            break;
          case TemperatureBracket.freezing:
            score = math.min(40.0, score - 45.0);
            break;
          default:
            break;
        }
        score = score.clamp(0.0, 100.0);
      }
      return score.clamp(0.0, 100.0);
    }

    double compute3ItemWeatherScore(int idxTop, int idxBottom, int idxOuter) {
      if (effectiveTemp == null) return 50.0;
      double score =
          (itemTempByIdx[idxTop] + itemTempByIdx[idxBottom] + itemTempByIdx[idxOuter]) /
              3.0;
      if (activeBracket == TemperatureBracket.hot ||
          activeBracket == TemperatureBracket.warm) {
        score = (score - 25.0).clamp(0.0, 100.0);
      }
      return score.clamp(0.0, 100.0);
    }

    final scoredCandidates = <_ScoredCandidate>[];
    final warnings = <String>[];

    void add2ItemCandidate(int tIdx, int bIdx) {
      final top = sanitized[tIdx];
      final bottom = sanitized[bIdx];
      final idA = top.clothesId;
      final idB = bottom.clothesId;
      final id0 = idA < idB ? idA : idB;
      final id1 = idA < idB ? idB : idA;

      final colorScore = pairColorMatrix[tIdx * n + bIdx].clamp(0.0, 100.0);
      final weatherScore = compute2ItemWeatherScore(tIdx, bIdx);
      final userScore =
          ((itemPrefByIdx[tIdx] + itemPrefByIdx[bIdx]) * 0.5).clamp(0.0, 100.0);
      final rawTotal =
          (0.4 * weatherScore + 0.4 * colorScore + 0.2 * userScore)
              .clamp(0.0, 100.0);

      scoredCandidates.add(
        _ScoredCandidate(
          top: top,
          bottom: bottom,
          rawTotalScore: rawTotal,
          id0: id0,
          id1: id1,
        ),
      );
    }

    void add3ItemCandidate(int tIdx, int bIdx, int oIdx) {
      final top = sanitized[tIdx];
      final bottom = sanitized[bIdx];
      final outer = sanitized[oIdx];

      // Sort the 3 indices in ascending order (since sanitized is sorted by clothesId ascending,
      // sorting indices is identical to sorting by clothesId and ensures identical IEEE 754 addition order!)
      int i0 = tIdx, i1 = bIdx, i2 = oIdx;
      if (i0 > i1) {
        final tmp = i0;
        i0 = i1;
        i1 = tmp;
      }
      if (i1 > i2) {
        final tmp = i1;
        i1 = i2;
        i2 = tmp;
      }
      if (i0 > i1) {
        final tmp = i0;
        i0 = i1;
        i1 = tmp;
      }

      final c01 = pairColorMatrix[i0 * n + i1];
      final c02 = pairColorMatrix[i0 * n + i2];
      final c12 = pairColorMatrix[i1 * n + i2];
      final colorScore = ((c01 + c02 + c12) / 3.0).clamp(0.0, 100.0);
      final weatherScore = compute3ItemWeatherScore(tIdx, bIdx, oIdx);
      final userScore =
          ((itemPrefByIdx[tIdx] + itemPrefByIdx[bIdx] + itemPrefByIdx[oIdx]) /
                  3.0)
              .clamp(0.0, 100.0);
      final rawTotal =
          (0.4 * weatherScore + 0.4 * colorScore + 0.2 * userScore)
              .clamp(0.0, 100.0);

      scoredCandidates.add(
        _ScoredCandidate(
          top: top,
          bottom: bottom,
          outer: outer,
          rawTotalScore: rawTotal,
          id0: sanitized[i0].clothesId,
          id1: sanitized[i1].clothesId,
          id2: sanitized[i2].clothesId,
        ),
      );
    }

    if (effectiveTemp == null) {
      warnings.add('기온 미반영: 색상 조화와 만족도 기록을 중심으로 추천합니다.');
      for (final tIdx in topIndices) {
        for (final bIdx in bottomIndices) {
          add2ItemCandidate(tIdx, bIdx);
          for (final oIdx in outerIndices) {
            add3ItemCandidate(tIdx, bIdx, oIdx);
          }
        }
      }
    } else if (effectiveTemp >= 23.0) {
      for (final tIdx in topIndices) {
        for (final bIdx in bottomIndices) {
          add2ItemCandidate(tIdx, bIdx);
        }
      }
    } else if (effectiveTemp >= 17.0) {
      for (final tIdx in topIndices) {
        for (final bIdx in bottomIndices) {
          add2ItemCandidate(tIdx, bIdx);
          for (final oIdx in outerIndices) {
            add3ItemCandidate(tIdx, bIdx, oIdx);
          }
        }
      }
    } else {
      if (outerIndices.isNotEmpty) {
        for (final tIdx in topIndices) {
          for (final bIdx in bottomIndices) {
            for (final oIdx in outerIndices) {
              add3ItemCandidate(tIdx, bIdx, oIdx);
            }
          }
        }
      } else {
        warnings.add(
            '현재 기온(${effectiveTemp.toStringAsFixed(1)}°C)에는 아우터 착용이 권장되나 등록된 아우터가 없습니다.');
        for (final tIdx in topIndices) {
          for (final bIdx in bottomIndices) {
            add2ItemCandidate(tIdx, bIdx);
          }
        }
      }
    }

    scoredCandidates.sort(_compareScoredCandidates);
    final takeCount = limit < 0
        ? 0
        : (limit < scoredCandidates.length ? limit : scoredCandidates.length);

    final selected = <RecommendedOutfit>[];
    for (int i = 0; i < takeCount; i++) {
      final sc = scoredCandidates[i];
      selected.add(
        _evaluateCandidateOutfit(
          top: sc.top,
          bottom: sc.bottom,
          outer: sc.outer,
          itemPreferences: itemPreferences,
          effectiveTemp: effectiveTemp,
          effectiveSource: effectiveSource,
        ),
      );
    }

    return TodayRecommendationResult(
      status: RecommendationStatus.ready,
      outfits: List.unmodifiable(selected),
      missingCategories: const [],
      warnings: List.unmodifiable(warnings),
      message: selected.isEmpty
          ? '조합 가능한 코디를 찾지 못했습니다.'
          : '오늘의 추천 코디 ${selected.length}건을 계산했습니다.',
      temperatureSource: effectiveSource,
      referenceTemperature: effectiveTemp,
      candidateCount: scoredCandidates.length,
    );
  }

  /// Computes on-device 1:1 item pairing recommendations (up to [limit], default 8).
  /// Applies the same `0.4 * weather + 0.4 * color + 0.2 * user` composite formula.
  PairRecommendationResult recommendPairs({
    required int targetClothesId,
    required List<ClothesItem> closetItems,
    List<Outfit> outfits = const [],
    double? temperature,
    TemperatureSource temperatureSource = TemperatureSource.freshWeather,
    int limit = 8,
  }) {
    if (temperature != null) {
      TemperatureSuitabilityService.validateFiniteTemperature(temperature);
    }

    final effectiveSource =
        temperature == null ? TemperatureSource.none : temperatureSource;
    final effectiveTemp =
        effectiveSource == TemperatureSource.none ? null : temperature;

    final sanitized = _sanitizeClosetItems(closetItems);
    ClothesItem? target;
    for (final item in sanitized) {
      if (item.clothesId == targetClothesId) {
        target = item;
        break;
      }
    }

    if (target == null) {
      return PairRecommendationResult(
        status: PairingStatus.targetNotFound,
        targetItem: null,
        pairs: const [],
        message: '선택한 의류가 삭제되었거나 옷장에 존재하지 않습니다.',
        temperatureSource: effectiveSource,
        referenceTemperature: effectiveTemp,
      );
    }

    final targetCategory = target.category.trim();
    final compatibleCategories = _pairingCompatibility[targetCategory];
    if (compatibleCategories == null) {
      return PairRecommendationResult(
        status: PairingStatus.unsupportedCategory,
        targetItem: target,
        pairs: const [],
        message:
            '현재 1:1 페어링 추천은 상의, 하의, 아우터 카테고리에 대해 지원합니다. (선택: $targetCategory)',
        temperatureSource: effectiveSource,
        referenceTemperature: effectiveTemp,
      );
    }

    final itemPreferences = computeItemPreferenceScores(
      closetItems: sanitized,
      outfits: outfits,
    );

    final targetResolvedColor = _colorService.resolveItemColor(target);
    final pairs = <RecommendedPairItem>[];
    for (final candidate in sanitized) {
      if (candidate.clothesId == target.clothesId) continue;
      if (!compatibleCategories.contains(candidate.category.trim())) continue;

      final pairItems = <ClothesItem>[target, candidate];
      final colorEval = _colorService.evaluateResolvedPair(
        targetResolvedColor,
        _colorService.resolveItemColor(candidate),
      );
      final tempEval = _temperatureService.evaluateOutfit(
        pairItems,
        temperature: effectiveTemp,
        source: effectiveSource,
        enforceOuterPolicy: false,
      );
      final userScore = _averagePreferenceScore(pairItems, itemPreferences);

      final breakdown = ScoreBreakdown(
        weatherScore: tempEval.score,
        colorScore: colorEval.score,
        userScore: userScore,
      );

      final missingInfo = <String>[
        ...tempEval.missingInfo,
        if (colorEval.hasUnknownColor) '색상 정보 부족',
      ];

      pairs.add(
        RecommendedPairItem(
          item: candidate,
          harmonyType: colorEval.label,
          score: breakdown.matchScore,
          rawTotalScore: breakdown.rawTotalScore,
          breakdown: breakdown,
          reason: '${colorEval.reason} (${tempEval.bracket?.label ?? "기온 미반영"})',
          missingInfo: List.unmodifiable(missingInfo),
        ),
      );
    }

    if (pairs.isEmpty) {
      final neededStr = compatibleCategories.join(' 또는 ');
      return PairRecommendationResult(
        status: PairingStatus.noCandidates,
        targetItem: target,
        pairs: const [],
        message: '함께 매치할 $neededStr 의류가 옷장에 없습니다.',
        temperatureSource: effectiveSource,
        referenceTemperature: effectiveTemp,
      );
    }

    pairs.sort((a, b) {
      final diff = b.rawTotalScore - a.rawTotalScore;
      if (diff.abs() > 1e-9) {
        return diff > 0 ? 1 : -1;
      }
      return a.item.clothesId.compareTo(b.item.clothesId);
    });

    final selected = pairs.take(limit < 0 ? 0 : limit).toList(growable: false);
    return PairRecommendationResult(
      status: PairingStatus.ready,
      targetItem: target,
      pairs: List.unmodifiable(selected),
      message: '어울리는 페어링 아이템 ${selected.length}건을 찾았습니다.',
      temperatureSource: effectiveSource,
      referenceTemperature: effectiveTemp,
    );
  }
}

const recommendationEngine = RecommendationEngine();
