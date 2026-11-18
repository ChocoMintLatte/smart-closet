import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';

class WeatherBadge extends StatelessWidget {
  final double temperature;
  final String weatherCondition;
  final String? subtitle;

  const WeatherBadge({
    super.key,
    required this.temperature,
    required this.weatherCondition,
    this.subtitle,
  });

  IconData _getWeatherIcon(String condition) {
    switch (condition.toLowerCase()) {
      case 'clear':
        return Icons.wb_sunny_rounded;
      case 'rain':
      case 'drizzle':
        return Icons.water_drop_rounded;
      case 'snow':
        return Icons.ac_unit_rounded;
      case 'clouds':
        return Icons.cloud_rounded;
      default:
        return Icons.wb_cloudy_rounded;
    }
  }

  Color _getIconColor(String condition) {
    switch (condition.toLowerCase()) {
      case 'clear':
        return AppColors.sunny;
      case 'rain':
        return AppColors.rainy;
      case 'snow':
        return AppColors.accent;
      default:
        return AppColors.cloudy;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '현재 기온 ${temperature.toStringAsFixed(1)}도${subtitle != null ? ', $subtitle' : ''}',
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.cardBorder),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _getIconColor(weatherCondition).withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                _getWeatherIcon(weatherCondition),
                color: _getIconColor(weatherCondition),
                size: 28,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    "${temperature.toStringAsFixed(1)}°C",
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: const TextStyle(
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
    );
  }
}
