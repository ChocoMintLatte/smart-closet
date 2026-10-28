import 'dart:async';
import 'package:geolocator/geolocator.dart';

enum LocationFailureReason {
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
  timeout,
  error,
}

class LocationCoordinates {
  final double latitude;
  final double longitude;
  final bool isDefaultSeoul;

  const LocationCoordinates({
    required this.latitude,
    required this.longitude,
    this.isDefaultSeoul = false,
  });

  static const LocationCoordinates seoulDefault = LocationCoordinates(
    latitude: 37.5665,
    longitude: 126.9780,
    isDefaultSeoul: true,
  );
}

class LocationResult {
  final LocationCoordinates? coordinates;
  final LocationFailureReason? failureReason;
  final String? message;

  const LocationResult._({
    this.coordinates,
    this.failureReason,
    this.message,
  });

  factory LocationResult.success(LocationCoordinates coordinates) {
    return LocationResult._(coordinates: coordinates);
  }

  factory LocationResult.failure(
    LocationFailureReason reason,
    String message,
  ) {
    return LocationResult._(failureReason: reason, message: message);
  }

  bool get isSuccess => coordinates != null && failureReason == null;
}

/// Wrapper around Geolocator with injectable callbacks for deterministic unit testing.
class LocationService {
  final Future<bool> Function() _isLocationServiceEnabled;
  final Future<LocationPermission> Function() _checkPermission;
  final Future<LocationPermission> Function() _requestPermission;
  final Future<Position> Function() _getCurrentPosition;
  final Duration timeout;

  LocationService({
    Future<bool> Function()? isLocationServiceEnabled,
    Future<LocationPermission> Function()? checkPermission,
    Future<LocationPermission> Function()? requestPermission,
    Future<Position> Function()? getCurrentPosition,
    this.timeout = const Duration(seconds: 8),
  })  : _isLocationServiceEnabled =
            isLocationServiceEnabled ?? Geolocator.isLocationServiceEnabled,
        _checkPermission = checkPermission ?? Geolocator.checkPermission,
        _requestPermission = requestPermission ?? Geolocator.requestPermission,
        _getCurrentPosition = getCurrentPosition ??
            (() => Geolocator.getCurrentPosition(
                  desiredAccuracy: LocationAccuracy.low,
                ));

  Future<LocationResult> getCurrentLocation() async {
    try {
      final serviceEnabled = await _isLocationServiceEnabled();
      if (!serviceEnabled) {
        return LocationResult.failure(
          LocationFailureReason.serviceDisabled,
          '위치 서비스(GPS)가 꺼져 있습니다. 위치 서비스를 켜거나 서울 기본 위치로 조회해 주세요.',
        );
      }

      var permission = await _checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await _requestPermission();
      }

      if (permission == LocationPermission.denied) {
        return LocationResult.failure(
          LocationFailureReason.permissionDenied,
          '위치 권한이 거부되었습니다. 권한을 허용하거나 서울 기본 위치로 조회해 주세요.',
        );
      }

      if (permission == LocationPermission.deniedForever) {
        return LocationResult.failure(
          LocationFailureReason.permissionDeniedForever,
          '위치 권한이 영구 거부되었습니다. 기기 설정에서 권한을 허용하거나 서울 기본 위치로 조회해 주세요.',
        );
      }

      final position = await _getCurrentPosition().timeout(timeout);
      if (!position.latitude.isFinite || !position.longitude.isFinite) {
        return LocationResult.failure(
          LocationFailureReason.error,
          '유효한 현재 위치 좌표를 확인하지 못했습니다.',
        );
      }

      return LocationResult.success(
        LocationCoordinates(
          latitude: position.latitude,
          longitude: position.longitude,
          isDefaultSeoul: false,
        ),
      );
    } on TimeoutException {
      return LocationResult.failure(
        LocationFailureReason.timeout,
        '현재 위치 조회 시간이 초과되었습니다. 다시 시도하거나 서울 기본 위치로 조회해 주세요.',
      );
    } catch (_) {
      return LocationResult.failure(
        LocationFailureReason.error,
        '현재 위치를 확인하지 못했습니다. 다시 시도하거나 서울 기본 위치로 조회해 주세요.',
      );
    }
  }
}

final locationService = LocationService();
