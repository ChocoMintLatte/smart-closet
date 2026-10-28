import asyncio
import logging
import math
import re
import time
from collections import OrderedDict
from contextlib import asynccontextmanager
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import AsyncIterator, Callable, Dict, List, Optional, Tuple
import httpx

from app.core.config import settings
from app.core.exceptions import AIException
from app.schemas.weather import WeatherCurrentResponse

logger = logging.getLogger(__name__)

# 연속적인 8개 기온 구간 정의 (반열린 구간 [low, high), 실제 기온 기준)
# 참고용 일반 옷차림 안내 문구이며 6주차 온디바이스 코디 추천 엔진과 분리됨
TEMPERATURE_BRACKETS: List[Tuple[Optional[float], Optional[float], str, List[str]]] = [
    (28.0, None, "28℃ 이상 (한여름)", ["반팔", "민소매", "반바지", "린넨 셔츠", "샌들"]),
    (23.0, 28.0, "23℃ ~ 27℃ (초여름/늦봄)", ["반팔", "얇은 셔츠", "면바지", "반바지"]),
    (20.0, 23.0, "20℃ ~ 22℃ (선선한 봄/가을)", ["긴팔 티", "블라우스", "슬랙스", "얇은 가디건"]),
    (17.0, 20.0, "17℃ ~ 19℃ (가을/봄)", ["얇은 니트", "맨투맨", "가디건", "청바지"]),
    (12.0, 17.0, "12℃ ~ 16℃ (환절기 쌀쌀함)", ["자켓", "가디건", "야상", "청바지", "슬랙스"]),
    (9.0, 12.0, "9℃ ~ 11℃ (초겨울/늦가을)", ["트렌치코트", "자켓", "도톰한 니트", "기모바지"]),
    (5.0, 9.0, "5℃ ~ 8℃ (겨울 시작)", ["울 코트", "가죽 자켓", "히트텍", "니트"]),
    (None, 5.0, "4℃ 이하 (한겨울 추위)", ["롱패딩", "숏패딩", "두꺼운 코트", "목도리", "기모 의류"]),
]

PLACEHOLDER_API_KEYS = {
    "",
    "your_openweathermap_api_key_here",
    "changeme",
}


def _redact_secrets(text: str, api_key: Optional[str] = None) -> str:
    """Removes API key values from log messages or error strings."""
    sanitized = re.sub(r"appid=[^&\s]+", "appid=[REDACTED]", text)
    if api_key and api_key.strip():
        sanitized = sanitized.replace(api_key.strip(), "[REDACTED]")
    return sanitized


def _format_utc_iso(epoch_seconds: float) -> str:
    return (
        datetime.fromtimestamp(epoch_seconds, tz=timezone.utc)
        .replace(microsecond=0)
        .isoformat()
        .replace("+00:00", "Z")
    )


@dataclass(frozen=True)
class _CacheEntry:
    response: WeatherCurrentResponse
    expires_at_epoch: float


@dataclass
class _KeyLockEntry:
    lock: asyncio.Lock = field(default_factory=asyncio.Lock)
    waiters: int = 0


class WeatherService:
    """
    OpenWeatherMap 현재 날씨 프록시 및 30분 인메모리 캐시 서비스.
    - 프로세스 메모리 캐시를 사용하므로 서버 재시작 시 캐시는 초기화됩니다.
    - 좌표는 소수점 둘째 자리(약 1.1km 격자)로 반올림하여 캐시 키를 생성합니다.
    - 성공 응답만 30분(1800초) 동안 캐싱하며, 동일 격자의 동시 요청은 단일 외부 호출로 병합합니다.
    """

    OPENWEATHER_URL = "https://api.openweathermap.org/data/2.5/weather"
    DEFAULT_TTL_SECONDS = 30 * 60  # 30분 (1800초)
    DEFAULT_MAX_CACHE_SIZE = 128
    DEFAULT_TIMEOUT_SECONDS = 5.0

    def __init__(
        self,
        *,
        clock: Callable[[], float] = time.time,
        ttl_seconds: float = DEFAULT_TTL_SECONDS,
        max_cache_size: int = DEFAULT_MAX_CACHE_SIZE,
        timeout_seconds: float = DEFAULT_TIMEOUT_SECONDS,
        transport: Optional[httpx.AsyncBaseTransport] = None,
        api_key_getter: Optional[Callable[[], str]] = None,
    ) -> None:
        self._clock = clock
        self._ttl_seconds = float(ttl_seconds)
        self._max_cache_size = int(max_cache_size)
        self._timeout_seconds = float(timeout_seconds)
        self._transport = transport
        self._api_key_getter = api_key_getter or (lambda: settings.OPENWEATHER_API_KEY)
        self._cache: "OrderedDict[Tuple[float, float], _CacheEntry]" = OrderedDict()
        self._inflight_locks: Dict[Tuple[float, float], _KeyLockEntry] = {}
        self._state_lock = asyncio.Lock()

    def clear_cache(self) -> None:
        """Clears in-memory weather cache (used in tests or manual reset)."""
        self._cache.clear()
        self._inflight_locks.clear()

    @staticmethod
    def validate_coordinates(lat: float, lon: float) -> Tuple[float, float]:
        """Validates that latitude and longitude are finite numbers within valid geographic bounds."""
        if (
            isinstance(lat, bool)
            or isinstance(lon, bool)
            or not isinstance(lat, (int, float))
            or not isinstance(lon, (int, float))
        ):
            raise AIException(
                status_code=422,
                code="INVALID_COORDINATES",
                message="위도와 경도는 유한한 숫자여야 합니다.",
            )

        lat_f = float(lat)
        lon_f = float(lon)
        if not math.isfinite(lat_f) or not math.isfinite(lon_f):
            raise AIException(
                status_code=422,
                code="INVALID_COORDINATES",
                message="위도와 경도는 유한한 숫자(NaN/Inf 불가)여야 합니다.",
            )

        if not (-90.0 <= lat_f <= 90.0) or not (-180.0 <= lon_f <= 180.0):
            raise AIException(
                status_code=422,
                code="INVALID_COORDINATES",
                message="위도는 -90~90, 경도는 -180~180 범위여야 합니다.",
            )

        return lat_f, lon_f

    @staticmethod
    def make_cache_key(lat: float, lon: float) -> Tuple[float, float]:
        """Rounds coordinates to 2 decimal places and normalizes -0.0 to 0.0."""
        lat_r = round(float(lat), 2)
        lon_r = round(float(lon), 2)
        if lat_r == 0.0:
            lat_r = 0.0
        if lon_r == 0.0:
            lon_r = 0.0
        return (lat_r, lon_r)

    def get_temperature_bracket(self, temp: float) -> Tuple[str, List[str]]:
        """
        Maps any finite temperature (℃) to one of 8 continuous brackets:
        1: temp >= 28
        2: 23 <= temp < 28
        3: 20 <= temp < 23
        4: 17 <= temp < 20
        5: 12 <= temp < 17
        6: 9 <= temp < 12
        7: 5 <= temp < 9
        8: temp < 5
        """
        if not isinstance(temp, (int, float)) or isinstance(temp, bool) or not math.isfinite(float(temp)):
            raise ValueError("Temperature must be a finite number")

        t = float(temp)
        for low, high, label, categories in TEMPERATURE_BRACKETS:
            if low is not None and t < low:
                continue
            if high is not None and t >= high:
                continue
            return label, list(categories)

        # Unreachable for any finite float, kept as defensive guard
        raise ValueError(f"Could not classify temperature: {temp}")

    def _get_valid_cached(self, key: Tuple[float, float], now: float) -> Optional[WeatherCurrentResponse]:
        entry = self._cache.get(key)
        if entry is None:
            return None
        if now >= entry.expires_at_epoch:
            self._cache.pop(key, None)
            return None
        # Move to end for LRU ordering and return cached copy with cached=True
        self._cache.move_to_end(key)
        return entry.response.model_copy(update={"cached": True})

    def _store_cache(self, key: Tuple[float, float], response: WeatherCurrentResponse, now: float) -> None:
        # 1. Purge expired entries first
        expired_keys = [k for k, v in self._cache.items() if now >= v.expires_at_epoch]
        for k in expired_keys:
            self._cache.pop(k, None)

        # 2. Enforce max_cache_size
        if key in self._cache:
            self._cache.pop(key, None)
        while len(self._cache) >= self._max_cache_size and self._max_cache_size > 0:
            self._cache.popitem(last=False)

        if self._max_cache_size > 0:
            self._cache[key] = _CacheEntry(
                response=response.model_copy(update={"cached": False}),
                expires_at_epoch=now + self._ttl_seconds,
            )

    @asynccontextmanager
    async def _acquire_key_lock(self, key: Tuple[float, float]) -> AsyncIterator[None]:
        """
        Acquires a per-coordinate lock for single-flight coalescing and removes
        the lock entry from `_inflight_locks` once the last active/waiting request finishes.
        """
        async with self._state_lock:
            entry = self._inflight_locks.get(key)
            if entry is None:
                entry = _KeyLockEntry()
                self._inflight_locks[key] = entry
            entry.waiters += 1

        try:
            async with entry.lock:
                yield
        finally:
            async with self._state_lock:
                entry.waiters -= 1
                if entry.waiters <= 0 and self._inflight_locks.get(key) is entry:
                    self._inflight_locks.pop(key, None)

    async def fetch_current_weather(
        self, lat: float = 37.5665, lon: float = 126.9780
    ) -> WeatherCurrentResponse:
        """
        Fetches current weather for (lat, lon) via OpenWeatherMap API with 30-minute in-memory caching.
        Raises AIException on invalid coordinates, missing API key, or any upstream failure.
        Never returns fake/mock weather on error.
        """
        lat_f, lon_f = self.validate_coordinates(lat, lon)
        cache_key = self.make_cache_key(lat_f, lon_f)

        now = float(self._clock())
        cached = self._get_valid_cached(cache_key, now)
        if cached is not None:
            return cached

        async with self._acquire_key_lock(cache_key):
            now = float(self._clock())
            cached = self._get_valid_cached(cache_key, now)
            if cached is not None:
                return cached

            fresh_response = await self._fetch_from_upstream(cache_key[0], cache_key[1])
            store_time = float(self._clock())
            self._store_cache(cache_key, fresh_response, store_time)
            return fresh_response

    async def _fetch_from_upstream(self, lat: float, lon: float) -> WeatherCurrentResponse:
        raw_key = (self._api_key_getter() or "").strip()
        if not raw_key or raw_key in PLACEHOLDER_API_KEYS:
            raise AIException(
                status_code=503,
                code="WEATHER_API_KEY_MISSING",
                message="서버에 날씨 API 키가 설정되지 않았습니다.",
            )

        params = {
            "lat": lat,
            "lon": lon,
            "appid": raw_key,
            "units": "metric",
            "lang": "kr",
        }

        try:
            async with httpx.AsyncClient(
                timeout=self._timeout_seconds,
                transport=self._transport,
            ) as client:
                resp = await client.get(self.OPENWEATHER_URL, params=params)
        except httpx.TimeoutException:
            logger.warning("OpenWeatherMap request timed out for (%s, %s)", lat, lon)
            raise AIException(
                status_code=504,
                code="WEATHER_UPSTREAM_TIMEOUT",
                message="기상 서비스 응답 시간이 초과되었습니다. 잠시 후 다시 시도해 주세요.",
            )
        except httpx.RequestError as exc:
            safe_msg = _redact_secrets(str(exc), raw_key)
            logger.warning("OpenWeatherMap request error for (%s, %s): %s", lat, lon, safe_msg)
            raise AIException(
                status_code=502,
                code="WEATHER_UPSTREAM_ERROR",
                message="기상 서비스 연결에 실패했습니다.",
            )
        except Exception as exc:
            safe_msg = _redact_secrets(str(exc), raw_key)
            logger.error("Unexpected weather proxy error for (%s, %s): %s", lat, lon, safe_msg)
            raise AIException(
                status_code=502,
                code="WEATHER_UPSTREAM_ERROR",
                message="기상 서비스 호출 중 오류가 발생했습니다.",
            )

        if resp.status_code in (401, 403):
            logger.warning("OpenWeatherMap authentication failed (HTTP %s)", resp.status_code)
            raise AIException(
                status_code=502,
                code="WEATHER_UPSTREAM_AUTH_ERROR",
                message="외부 기상 서비스 인증에 실패했습니다.",
            )

        if resp.status_code == 429:
            logger.warning("OpenWeatherMap rate limit exceeded (HTTP 429)")
            raise AIException(
                status_code=429,
                code="WEATHER_RATE_LIMITED",
                message="기상 서비스 호출 한도를 초과했습니다. 잠시 후 다시 시도해 주세요.",
            )

        if resp.status_code != 200:
            logger.warning("OpenWeatherMap returned non-200 status: %s", resp.status_code)
            raise AIException(
                status_code=502,
                code="WEATHER_UPSTREAM_ERROR",
                message="기상 서비스로부터 정상 응답을 받지 못했습니다.",
            )

        try:
            data = resp.json()
            if not isinstance(data, dict):
                raise ValueError("Response JSON root is not an object")

            main = data["main"]
            weather_list = data["weather"]
            if not isinstance(weather_list, list) or len(weather_list) == 0:
                raise ValueError("Missing weather array")
            weather_item = weather_list[0]
            wind = data.get("wind") or {}

            temp = float(main["temp"])
            feels_like = float(main["feels_like"])
            humidity_raw = main["humidity"]
            if isinstance(humidity_raw, bool) or not isinstance(humidity_raw, (int, float)):
                raise ValueError("Invalid humidity type")
            humidity = int(round(float(humidity_raw)))
            wind_speed = float(wind.get("speed", 0.0))

            if not (
                math.isfinite(temp)
                and math.isfinite(feels_like)
                and math.isfinite(wind_speed)
                and 0 <= humidity <= 100
                and wind_speed >= 0.0
            ):
                raise ValueError("Non-finite or out-of-range weather metrics")

            cond = str(weather_item["main"]).strip()
            desc = str(weather_item.get("description") or cond).strip()
            if not cond:
                raise ValueError("Empty weather_condition")

            fetched_epoch = float(self._clock())
            dt_raw = data.get("dt")
            if isinstance(dt_raw, (int, float)) and not isinstance(dt_raw, bool) and math.isfinite(float(dt_raw)) and float(dt_raw) > 0:
                observed_epoch = float(dt_raw)
            else:
                observed_epoch = fetched_epoch

            location_name = data.get("name")
            if location_name is not None:
                location_name = str(location_name).strip() or None

            bracket_name, rec_cats = self.get_temperature_bracket(temp)
        except (KeyError, IndexError, TypeError, ValueError) as exc:
            safe_msg = _redact_secrets(str(exc), raw_key)
            logger.warning("Corrupted OpenWeatherMap payload: %s", safe_msg)
            raise AIException(
                status_code=502,
                code="WEATHER_UPSTREAM_ERROR",
                message="기상 서비스 응답 데이터 형식이 올바르지 않습니다.",
            )

        return WeatherCurrentResponse(
            temperature=temp,
            feels_like=feels_like,
            weather_condition=cond,
            description=desc,
            humidity=humidity,
            wind_speed=wind_speed,
            temperature_bracket=bracket_name,
            recommended_categories=rec_cats,
            observed_at=_format_utc_iso(observed_epoch),
            fetched_at=_format_utc_iso(fetched_epoch),
            cache_expires_at=_format_utc_iso(fetched_epoch + self._ttl_seconds),
            cached=False,
            location_name=location_name,
        )


weather_service = WeatherService()
