import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/app_colors.dart';
import '../core/storage/local_backup_manager.dart';
import '../models/recommendation_result.dart';
import '../providers/recommendation_provider.dart';
import '../providers/weather_provider.dart';
import '../widgets/backup_restore_sheet.dart';
import '../widgets/clothes_image_widget.dart';
import '../widgets/weather_badge.dart';
import 'closet_screen.dart';
import 'clothes_add_screen.dart';
import 'outfit_canvas_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  final VoidCallback? onNavigateToCloset;
  final LocalBackupManager? backupManager;

  const HomeScreen({
    super.key,
    this.onNavigateToCloset,
    this.backupManager,
  });

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _currentCarouselIndex = 0;

  String _formatTime(DateTime utcTime) {
    final local = utcTime.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  void _navigateToCloset(BuildContext context) {
    if (widget.onNavigateToCloset != null) {
      widget.onNavigateToCloset!();
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => const ClosetScreen()),
      );
    }
  }

  Widget _buildTemperatureSourceBadge({
    required TemperatureSource source,
  }) {
    Color bg;
    Color border;
    Color textColor;
    IconData icon;

    switch (source) {
      case TemperatureSource.freshWeather:
        bg = const Color(0xFFE0F2FE);
        border = const Color(0xFFBAE6FD);
        textColor = const Color(0xFF0369A1);
        icon = Icons.cloud_outlined;
        break;
      case TemperatureSource.staleWeather:
        bg = const Color(0xFFFEF3C7);
        border = const Color(0xFFFDE68A);
        textColor = const Color(0xFF92400E);
        icon = Icons.history_rounded;
        break;
      case TemperatureSource.manualInput:
        bg = const Color(0xFFEDE9FE);
        border = const Color(0xFFDDD6FE);
        textColor = const Color(0xFF6D28D9);
        icon = Icons.edit_note_rounded;
        break;
      case TemperatureSource.none:
        bg = const Color(0xFFF3F4F6);
        border = const Color(0xFFE5E7EB);
        textColor = const Color(0xFF4B5563);
        icon = Icons.device_thermostat_outlined;
        break;
    }

    return Container(
      key: const ValueKey('temperature_source_badge'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: textColor),
          const SizedBox(width: 4),
          Text(
            source.badgeLabel,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showManualTemperatureDialog(
    BuildContext context,
    WidgetRef ref, {
    double? initialValue,
  }) async {
    final controller = TextEditingController(
      text: initialValue != null ? initialValue.toStringAsFixed(1) : '20.0',
    );
    String? errorText;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text("기온 직접 입력"),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "날씨 정보가 없거나 원하는 기온에 맞춰 추천받으려면 기온을 숫자로 입력해 주세요.",
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('manual_temp_input_field'),
                controller: controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: InputDecoration(
                  labelText: "기온 (°C)",
                  hintText: "예: 18.5",
                  errorText: errorText,
                  suffixText: "°C",
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("취소"),
            ),
            FilledButton(
              key: const ValueKey('manual_temp_submit_button'),
              onPressed: () {
                final parsed = double.tryParse(controller.text.trim());
                if (parsed == null || parsed.isNaN || parsed.isInfinite) {
                  setDialogState(() {
                    errorText = "유효한 숫자를 입력해 주세요.";
                  });
                  return;
                }
                if (parsed < -50 || parsed > 50) {
                  setDialogState(() {
                    errorText = "-50°C에서 50°C 사이를 입력해 주세요.";
                  });
                  return;
                }
                ref
                    .read(recommendationProvider.notifier)
                    .setManualTemperature(parsed);
                Navigator.pop(ctx);
              },
              child: const Text("적용"),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecommendationCard(
    BuildContext context,
    RecommendedOutfit rec,
    int index,
  ) {
    return Card(
      key: ValueKey('recommendation_card_$index'),
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.cardBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    "Top ${index + 1}",
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    rec.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    "${rec.matchScore}점",
                    style: const TextStyle(
                      color: AppColors.success,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 5,
              ),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: const Color(0xFFE2E8F0),
                ),
              ),
              child: Text(
                "기온 ${rec.breakdown.weatherContribution.round()}/40 · 색상 ${rec.breakdown.colorContribution.round()}/40 · 선호 ${rec.breakdown.userContribution.round()}/20",
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF475569),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: rec.items.map((item) {
                  return Container(
                    margin: const EdgeInsets.only(right: 12),
                    width: 72,
                    child: Column(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 64,
                            height: 64,
                            child: ClothesImageWidget(
                              imagePath: item.displayImageUrl,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.subCategory ?? item.category,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              rec.colorHarmony,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              rec.temperatureAdvice,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.accent,
              ),
            ),
            if (rec.missingInfo.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: rec.missingInfo.map((info) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: const Color(0xFFFDE68A),
                      ),
                    ),
                    child: Text(
                      info,
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFFB45309),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: ValueKey('open_canvas_from_rec_$index'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => OutfitCanvasScreen(
                        initialItems: rec.items,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.layers_outlined, size: 18),
                label: const Text('캔버스에서 코디하기'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final weatherState = ref.watch(weatherProvider);
    final weather = weatherState.currentWeather;
    final recommendationState = ref.watch(recommendationProvider);
    final todayResult = recommendationState.todayResult;
    final weatherNotifier = ref.read(weatherProvider.notifier);

    final isExpired = weather != null &&
        weather.isExpired(now: weatherNotifier.currentNow);
    final isStaleOrExpired = weatherState.isStale || isExpired;

    final effectiveSource = todayResult?.temperatureSource ??
        (recommendationState.isUsingManualTemperature
            ? TemperatureSource.manualInput
            : (weather != null
                ? (isStaleOrExpired
                    ? TemperatureSource.staleWeather
                    : TemperatureSource.freshWeather)
                : TemperatureSource.none));
    final effectiveTemp = todayResult?.referenceTemperature ??
        (recommendationState.isUsingManualTemperature
            ? recommendationState.manualTemperature
            : weather?.temperature);

    final outfits = todayResult?.outfits ?? const <RecommendedOutfit>[];
    if (outfits.isNotEmpty && _currentCarouselIndex >= outfits.length) {
      _currentCarouselIndex = outfits.length - 1;
    } else if (outfits.isEmpty) {
      _currentCarouselIndex = 0;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text("Smart Closet"),
        actions: [
          IconButton(
            key: const ValueKey('backup_restore_button'),
            tooltip: "백업 및 복원",
            icon: const Icon(Icons.backup_outlined),
            onPressed: () {
              showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => BackupRestoreSheet(
                  backupManager: widget.backupManager,
                ),
              );
            },
          ),
          IconButton(
            tooltip: "날씨 새로고침",
            icon: const Icon(Icons.refresh_rounded),
            onPressed: weatherState.isLoading
                ? null
                : () async {
                    await weatherNotifier.fetchWeatherAndRecommendations();
                    await ref
                        .read(recommendationProvider.notifier)
                        .refreshRecommendations();
                  },
          )
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await Future.wait([
            weatherNotifier.fetchWeatherAndRecommendations(),
            ref
                .read(recommendationProvider.notifier)
                .refreshRecommendations(),
          ]);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Non-blocking Weather Loading Card
              if (weatherState.isLoading && weather == null)
                Container(
                  key: const ValueKey('weather_loading_card'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: const Row(
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
                      SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "날씨 정보를 불러오는 중입니다…",
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              "로컬 추천과 옷장은 바로 이용할 수 있습니다.",
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

              if (weatherState.isLoading && weather != null)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: LinearProgressIndicator(),
                ),

              // Weather Error Banner
              if (weatherState.errorMessage != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            color: Color(0xFFDC2626),
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              weatherState.errorMessage!,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF991B1B),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          OutlinedButton.icon(
                            icon: const Icon(Icons.my_location_rounded, size: 16),
                            label: const Text("내 위치 다시 시도"),
                            onPressed: weatherState.isLoading
                                ? null
                                : () => weatherNotifier.fetchWeather(
                                      useSeoulFallback: false,
                                    ),
                          ),
                          FilledButton.tonalIcon(
                            icon: const Icon(Icons.location_city_rounded, size: 16),
                            label: const Text("서울 기본 위치로 조회"),
                            onPressed: weatherState.isLoading
                                ? null
                                : () => weatherNotifier
                                    .fetchWeatherForSeoulDefault(),
                          ),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.edit_note_rounded, size: 16),
                            label: const Text("기온 직접 입력"),
                            onPressed: () => _showManualTemperatureDialog(
                              context,
                              ref,
                              initialValue: effectiveTemp,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],

              // Weather Empty State Notice (No Weather, No Error)
              if (weather == null &&
                  !weatherState.isLoading &&
                  weatherState.errorMessage == null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.wb_sunny_outlined,
                              size: 22, color: AppColors.textMuted),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              "날씨 정보 없음",
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        "날씨를 불러오거나 원하는 기온을 직접 입력해 맞춤 코디를 추천받을 수 있습니다.",
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          OutlinedButton.icon(
                            icon: const Icon(Icons.my_location_rounded, size: 16),
                            label: const Text("날씨 불러오기"),
                            onPressed: () => weatherNotifier.fetchWeather(
                              useSeoulFallback: false,
                            ),
                          ),
                          FilledButton.tonalIcon(
                            icon: const Icon(Icons.location_city_rounded, size: 16),
                            label: const Text("서울 기본 위치로 조회"),
                            onPressed: () =>
                                weatherNotifier.fetchWeatherForSeoulDefault(),
                          ),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.edit_note_rounded, size: 16),
                            label: const Text("기온 직접 입력"),
                            onPressed: () => _showManualTemperatureDialog(
                              context,
                              ref,
                              initialValue: effectiveTemp,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],

              // Today's Weather Card (When weather != null)
              if (weather != null) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (weather.isDefaultLocation ||
                        weatherState.isUsingDefaultLocation)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: const Color(0xFFFCD34D)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.location_on_outlined,
                              size: 14,
                              color: Color(0xFF92400E),
                            ),
                            SizedBox(width: 4),
                            Text(
                              "기본 위치(서울) 기준",
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE0F2FE),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          "현재 위치 기준",
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0369A1),
                          ),
                        ),
                      ),
                    Text(
                      "조회 시각: ${_formatTime(weather.fetchedAt)}",
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (isStaleOrExpired)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEE2E2),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          weatherState.isStale
                              ? "오래된 날씨 데이터 (갱신 실패)"
                              : "오래된 날씨 데이터 (30분 경과)",
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFB91C1C),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                WeatherBadge(
                  temperature: weather.temperature,
                  weatherCondition: weather.weatherCondition,
                  subtitle:
                      "체감 ${weather.feelsLike.toStringAsFixed(1)}°C • ${weather.description}",
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.tips_and_updates_rounded,
                        color: AppColors.accent,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              weather.temperatureBracket,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1E3A8A),
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              "옷차림 안내: ${weather.recommendedCategories.join(', ')}",
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF3B82F6),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 20),

              // Quick Action Buttons (Responsive Wrap, >=48dp minHeight)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    icon: const Icon(Icons.camera_alt_rounded, size: 18),
                    label: const Text("옷 등록하기"),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const ClothesAddScreen(),
                        ),
                      );
                    },
                  ),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    icon: const Icon(Icons.checkroom_rounded, size: 18),
                    label: const Text("옷장 둘러보기"),
                    onPressed: () => _navigateToCloset(context),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      side: const BorderSide(color: AppColors.primary),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(
                      Icons.style_rounded,
                      size: 18,
                      color: AppColors.primary,
                    ),
                    label: const Text(
                      "코디 만들기",
                      style: TextStyle(color: AppColors.primary),
                    ),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const OutfitCanvasScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ),

              const SizedBox(height: 24),

              // Recommendation Section Header
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      "오늘 날씨 맞춤 추천 코디",
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  if (recommendationState.isUsingManualTemperature)
                    TextButton.icon(
                      key: const ValueKey('use_current_weather_button'),
                      onPressed: () => ref
                          .read(recommendationProvider.notifier)
                          .useCurrentWeather(),
                      icon: const Icon(Icons.wb_sunny_outlined, size: 16),
                      label: const Text(
                        "현재 날씨 사용",
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),

              // Temperature Source Info & Manual Temperature Trigger
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _buildTemperatureSourceBadge(
                    source: effectiveSource,
                  ),
                  if (effectiveSource == TemperatureSource.manualInput &&
                      effectiveTemp != null)
                    Text(
                      "${effectiveTemp.toStringAsFixed(1)}°C",
                      key: const ValueKey('effective_temperature_text'),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  OutlinedButton.icon(
                    key: const ValueKey('manual_temp_button'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      minimumSize: const Size(48, 48),
                      tapTargetSize: MaterialTapTargetSize.padded,
                    ),
                    onPressed: () => _showManualTemperatureDialog(
                      context,
                      ref,
                      initialValue: effectiveTemp,
                    ),
                    icon: const Icon(Icons.thermostat_outlined, size: 14),
                    label: Text(
                      recommendationState.isUsingManualTemperature
                          ? "기온 변경"
                          : "기온 직접 입력",
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              if (recommendationState.isLoading && todayResult == null)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (recommendationState.errorMessage != null &&
                  (todayResult == null || !todayResult.hasRecommendations))
                Container(
                  key: const ValueKey('recommendation_error_container'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 44,
                        color: AppColors.error,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        recommendationState.errorMessage!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          ElevatedButton.icon(
                            key: const ValueKey('retry_recommendation_button'),
                            style: ElevatedButton.styleFrom(
                              minimumSize: const Size(48, 48),
                            ),
                            icon: const Icon(Icons.refresh_rounded, size: 16),
                            label: const Text("다시 추천받기"),
                            onPressed: () => ref
                                .read(recommendationProvider.notifier)
                                .refreshRecommendations(),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(48, 48),
                            ),
                            icon: const Icon(Icons.checkroom_rounded, size: 16),
                            label: const Text("옷장 둘러보기"),
                            onPressed: () => _navigateToCloset(context),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              else if (todayResult == null || !todayResult.hasRecommendations)
                Container(
                  key: const ValueKey('insufficient_recommendations_container'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.checkroom_outlined,
                        size: 48,
                        color: AppColors.textMuted,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        todayResult?.message ??
                            "추천을 위해 상의와 하의가 각각 1벌 이상 필요합니다.",
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (todayResult != null &&
                          todayResult.missingCategories.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          children: todayResult.missingCategories
                              .map(
                                (c) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF2F2),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: const Color(0xFFFECACA),
                                    ),
                                  ),
                                  child: Text(
                                    "$c 필요",
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFFDC2626),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              minimumSize: const Size(0, 48),
                            ),
                            icon: const Icon(Icons.camera_alt_rounded, size: 16),
                            label: const Text("옷 등록하기"),
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const ClothesAddScreen(),
                                ),
                              );
                            },
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 48),
                            ),
                            icon: const Icon(Icons.checkroom_rounded, size: 16),
                            label: const Text("옷장 둘러보기"),
                            onPressed: () => _navigateToCloset(context),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              else ...[
                // Carousel Top Controls (Page Indicator & Prev/Next Buttons)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        key: const ValueKey('recommendation_page_indicator'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          "${_currentCarouselIndex + 1} / ${outfits.length}",
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          IconButton(
                            key: const ValueKey('carousel_prev_button'),
                            icon: const Icon(Icons.chevron_left_rounded),
                            tooltip: '이전 추천 코디',
                            onPressed: _currentCarouselIndex > 0
                                ? () => setState(() => _currentCarouselIndex--)
                                : null,
                          ),
                          IconButton(
                            key: const ValueKey('carousel_next_button'),
                            icon: const Icon(Icons.chevron_right_rounded),
                            tooltip: '다음 추천 코디',
                            onPressed: _currentCarouselIndex <
                                    outfits.length - 1
                                ? () => setState(() => _currentCarouselIndex++)
                                : null,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Top 3 Recommendation Carousel with Swipe Support
                GestureDetector(
                  key: const ValueKey('recommendation_carousel'),
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragEnd: (details) {
                    final velocity = details.primaryVelocity;
                    if (velocity != null) {
                      if (velocity < -100 &&
                          _currentCarouselIndex < outfits.length - 1) {
                        setState(() => _currentCarouselIndex++);
                      } else if (velocity > 100 && _currentCarouselIndex > 0) {
                        setState(() => _currentCarouselIndex--);
                      }
                    }
                  },
                  child: _buildRecommendationCard(
                    context,
                    outfits[_currentCarouselIndex],
                    _currentCarouselIndex,
                  ),
                ),

                // Page Indicator Dots
                if (outfits.length > 1) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(outfits.length, (i) {
                      final isActive = i == _currentCarouselIndex;
                      return Semantics(
                        button: true,
                        selected: isActive,
                        label: '추천 코디 ${i + 1}번 보기',
                        child: InkWell(
                          key: ValueKey('carousel_dot_$i'),
                          borderRadius: BorderRadius.circular(24),
                          onTap: () =>
                              setState(() => _currentCarouselIndex = i),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            child: Center(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                width: isActive ? 20 : 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: isActive
                                      ? AppColors.primary
                                      : Colors.grey.shade300,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
