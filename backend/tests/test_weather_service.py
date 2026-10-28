"""
Smart Digital Closet - Weather Service & Proxy Endpoint Comprehensive Tests.

Thorough test suite covering all Step 1 & Step 5 backend requirements:
1. Normal response transformation & FastAPI endpoint integration (GET /api/v1/weather/current)
2. Coordinate validation (out-of-range, non-finite, non-numeric strings, boundary values)
3. Error handling & secret protection (missing key, auth error, rate limit, timeout, upstream errors, secret redaction)
4. 30-minute in-memory cache (TTL expiration, coordinate rounding, concurrency coalescing, error non-caching, LRU eviction)
5. Continuous 8 temperature brackets (boundaries, decimal gaps, temperature vs feels_like separation)

All tests use injectable clocks (`FakeClock`) and `httpx.MockTransport`.
Zero real network calls, zero real sleep/waiting.
"""

import asyncio
import json
import logging
import math
from typing import Any, Callable, Dict, List, Optional
import httpx
from httpx import ASGITransport, AsyncClient, MockTransport, Request, Response
import pytest

from app.core.exceptions import AIException
from app.main import app
from app.schemas.weather import WeatherCurrentResponse
from app.services.weather_service import (
    TEMPERATURE_BRACKETS,
    WeatherService,
    _redact_secrets,
    weather_service,
)


class FakeClock:
    """Deterministic, mockable clock for TTL and cache expiration tests."""

    def __init__(self, initial_time: float = 1700000000.0) -> None:
        self._time = float(initial_time)

    def __call__(self) -> float:
        return self._time

    def advance(self, seconds: float) -> None:
        self._time += float(seconds)

    def set(self, timestamp: float) -> None:
        self._time = float(timestamp)


def make_owm_payload(
    temp: float = 18.5,
    feels_like: float = 17.2,
    condition: str = "Clear",
    description: str = "맑음",
    humidity: int = 45,
    wind_speed: float = 2.5,
    dt: Optional[int] = 1700000000,
    name: Optional[str] = "Seoul",
) -> Dict[str, Any]:
    """Generates a standard OpenWeatherMap 2.5 weather JSON payload."""
    payload: Dict[str, Any] = {
        "coord": {"lon": 126.98, "lat": 37.57},
        "weather": [
            {
                "id": 800,
                "main": condition,
                "description": description,
                "icon": "01d",
            }
        ],
        "main": {
            "temp": temp,
            "feels_like": feels_like,
            "temp_min": temp - 2.0,
            "temp_max": temp + 2.0,
            "pressure": 1013,
            "humidity": humidity,
        },
        "wind": {
            "speed": wind_speed,
            "deg": 180,
        },
    }
    if dt is not None:
        payload["dt"] = dt
    if name is not None:
        payload["name"] = name
    return payload


@pytest.fixture(autouse=True)
def reset_global_weather_service():
    """Ensures each test starts and ends with clean weather_service global state."""
    original_clock = weather_service._clock
    original_transport = weather_service._transport
    original_key_getter = weather_service._api_key_getter
    original_ttl = weather_service._ttl_seconds
    original_max_size = weather_service._max_cache_size

    weather_service.clear_cache()
    yield
    weather_service.clear_cache()
    weather_service._clock = original_clock
    weather_service._transport = original_transport
    weather_service._api_key_getter = original_key_getter
    weather_service._ttl_seconds = original_ttl
    weather_service._max_cache_size = original_max_size


# ==============================================================================
# 1. Normal Response Transformation & FastAPI Endpoint Integration
# ==============================================================================


@pytest.mark.asyncio
async def test_service_normal_response_transformation():
    """Verifies that OpenWeatherMap response is correctly transformed into WeatherCurrentResponse."""
    clock = FakeClock(1700000000.0)  # 2023-11-14T22:13:20Z
    payload = make_owm_payload(
        temp=18.5,
        feels_like=17.2,
        condition="Clear",
        description="맑음",
        humidity=45,
        wind_speed=2.5,
        dt=1700000000,
        name="Seoul",
    )

    transport = MockTransport(lambda req: Response(200, json=payload))
    service = WeatherService(
        clock=clock,
        transport=transport,
        api_key_getter=lambda: "valid-test-key",
    )

    result = await service.fetch_current_weather(lat=37.5665, lon=126.9780)

    assert isinstance(result, WeatherCurrentResponse)
    assert result.temperature == 18.5
    assert result.feels_like == 17.2
    assert result.weather_condition == "Clear"
    assert result.description == "맑음"
    assert result.humidity == 45
    assert result.wind_speed == 2.5
    assert result.temperature_bracket == "17℃ ~ 19℃ (가을/봄)"
    assert result.recommended_categories == ["얇은 니트", "맨투맨", "가디건", "청바지"]
    assert result.observed_at == "2023-11-14T22:13:20Z"
    assert result.fetched_at == "2023-11-14T22:13:20Z"
    assert result.cache_expires_at == "2023-11-14T22:43:20Z"
    assert result.cached is False
    assert result.location_name == "Seoul"


@pytest.mark.asyncio
async def test_service_observed_at_fallback_when_dt_missing():
    """When dt is missing or invalid in upstream payload, observed_at falls back to fetched_at."""
    clock = FakeClock(1700000500.0)
    payload = make_owm_payload(temp=21.0, dt=None)

    transport = MockTransport(lambda req: Response(200, json=payload))
    service = WeatherService(
        clock=clock,
        transport=transport,
        api_key_getter=lambda: "valid-key",
    )

    result = await service.fetch_current_weather(37.5665, 126.9780)
    assert result.observed_at == result.fetched_at


@pytest.mark.asyncio
async def test_service_location_name_cleaning():
    """Location name is stripped or converted to None if whitespace or missing."""
    clock = FakeClock(1700000000.0)

    # Empty/whitespace location name
    payload1 = make_owm_payload(name="   ")
    transport1 = MockTransport(lambda req: Response(200, json=payload1))
    service1 = WeatherService(clock=clock, transport=transport1, api_key_getter=lambda: "key")
    res1 = await service1.fetch_current_weather(37.5665, 126.9780)
    assert res1.location_name is None

    # Missing location name
    payload2 = make_owm_payload(name=None)
    transport2 = MockTransport(lambda req: Response(200, json=payload2))
    service2 = WeatherService(clock=clock, transport=transport2, api_key_getter=lambda: "key")
    res2 = await service2.fetch_current_weather(37.5665, 126.9780)
    assert res2.location_name is None


@pytest.mark.asyncio
async def test_endpoint_get_current_weather_integration():
    """Tests GET /api/v1/weather/current integration via AsyncClient with MockTransport."""
    clock = FakeClock(1700000000.0)
    payload = make_owm_payload(
        temp=18.5,
        feels_like=17.2,
        condition="Clear",
        description="맑음",
        humidity=45,
        wind_speed=2.5,
        dt=1700000000,
        name="Seoul",
    )

    weather_service._clock = clock
    weather_service._transport = MockTransport(lambda req: Response(200, json=payload))
    weather_service._api_key_getter = lambda: "test-api-key"

    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        response = await ac.get("/api/v1/weather/current?lat=37.5665&lon=126.9780")

    assert response.status_code == 200
    data = response.json()
    assert data["temperature"] == 18.5
    assert data["feels_like"] == 17.2
    assert data["weather_condition"] == "Clear"
    assert data["description"] == "맑음"
    assert data["humidity"] == 45
    assert data["wind_speed"] == 2.5
    assert data["temperature_bracket"] == "17℃ ~ 19℃ (가을/봄)"
    assert data["recommended_categories"] == ["얇은 니트", "맨투맨", "가디건", "청바지"]
    assert data["observed_at"] == "2023-11-14T22:13:20Z"
    assert data["fetched_at"] == "2023-11-14T22:13:20Z"
    assert data["cache_expires_at"] == "2023-11-14T22:43:20Z"
    assert data["cached"] is False
    assert data["location_name"] == "Seoul"


@pytest.mark.asyncio
async def test_endpoint_default_query_parameters():
    """Omitting lat and lon in GET /api/v1/weather/current uses default coordinates (Seoul)."""
    clock = FakeClock(1700000000.0)
    payload = make_owm_payload()

    weather_service._clock = clock
    weather_service._transport = MockTransport(lambda req: Response(200, json=payload))
    weather_service._api_key_getter = lambda: "test-api-key"

    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        response = await ac.get("/api/v1/weather/current")

    assert response.status_code == 200
    data = response.json()
    assert data["temperature"] == 18.5
    assert data["location_name"] == "Seoul"


# ==============================================================================
# 2. Coordinate Validation
# ==============================================================================


@pytest.mark.parametrize(
    "lat,lon",
    [
        (-90.1, 126.98),
        (90.1, 126.98),
        (37.56, -180.1),
        (37.56, 180.1),
        (-100.0, 50.0),
        (50.0, 200.0),
    ],
)
def test_coordinates_out_of_range_service(lat: float, lon: float):
    """Direct coordinate validation raises 422 INVALID_COORDINATES for out-of-range bounds."""
    with pytest.raises(AIException) as exc_info:
        WeatherService.validate_coordinates(lat, lon)
    assert exc_info.value.status_code == 422
    assert exc_info.value.code == "INVALID_COORDINATES"


@pytest.mark.parametrize(
    "lat,lon",
    [
        (-90.1, 126.98),
        (90.1, 126.98),
        (37.56, -180.1),
        (37.56, 180.1),
    ],
)
@pytest.mark.asyncio
async def test_coordinates_out_of_range_endpoint(lat: float, lon: float):
    """FastAPI endpoint returns 422 with code INVALID_COORDINATES for out-of-range bounds."""
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        response = await ac.get(f"/api/v1/weather/current?lat={lat}&lon={lon}")
    assert response.status_code == 422
    data = response.json()
    assert data["detail"]["code"] == "INVALID_COORDINATES"


@pytest.mark.parametrize(
    "lat,lon",
    [
        (float("nan"), 126.98),
        (37.56, float("nan")),
        (float("inf"), 126.98),
        (-float("inf"), 126.98),
        (37.56, float("inf")),
        (37.56, -float("inf")),
        (True, 126.98),
        (37.56, False),
        ("37.56", 126.98),
        (37.56, "126.98"),
    ],
)
def test_coordinates_non_finite_and_types_service(lat: Any, lon: Any):
    """validate_coordinates rejects non-finite numbers and boolean/string types."""
    with pytest.raises(AIException) as exc_info:
        WeatherService.validate_coordinates(lat, lon)
    assert exc_info.value.status_code == 422
    assert exc_info.value.code == "INVALID_COORDINATES"


@pytest.mark.parametrize(
    "query",
    [
        "lat=abc&lon=126.98",
        "lat=37.56&lon=xyz",
        "lat=nan&lon=126.98",
        "lat=inf&lon=126.98",
        "lat=-inf&lon=126.98",
        "lat=37.56&lon=nan",
        "lat=&lon=126.98",
    ],
)
@pytest.mark.asyncio
async def test_endpoint_invalid_query_strings(query: str):
    """Non-numeric query strings trigger 422 INVALID_COORDINATES via validation handler."""
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        response = await ac.get(f"/api/v1/weather/current?{query}")
    assert response.status_code == 422
    data = response.json()
    assert data["detail"]["code"] == "INVALID_COORDINATES"


@pytest.mark.parametrize(
    "lat,lon",
    [
        (-90.0, 0.0),
        (90.0, 0.0),
        (0.0, -180.0),
        (0.0, 180.0),
        (0.0, 0.0),
        (-0.0, -0.0),
    ],
)
def test_coordinates_boundary_values_success(lat: float, lon: float):
    """Boundary coordinates (-90, 90, -180, 180, 0, -0.0) successfully pass validation."""
    valid_lat, valid_lon = WeatherService.validate_coordinates(lat, lon)
    assert math.isfinite(valid_lat)
    assert math.isfinite(valid_lon)


@pytest.mark.asyncio
async def test_endpoint_boundary_coordinates_success():
    """Boundary coordinates succeed with 200 OK through the FastAPI endpoint."""
    weather_service._clock = FakeClock()
    weather_service._transport = MockTransport(lambda req: Response(200, json=make_owm_payload()))
    weather_service._api_key_getter = lambda: "test-key"

    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        res1 = await ac.get("/api/v1/weather/current?lat=-90&lon=180")
        assert res1.status_code == 200

        res2 = await ac.get("/api/v1/weather/current?lat=0&lon=-0.0")
        assert res2.status_code == 200


def test_cache_key_normalization_negative_zero():
    """make_cache_key normalizes -0.0 to 0.0 and rounds to 2 decimal places."""
    assert WeatherService.make_cache_key(-0.0, -0.0) == (0.0, 0.0)
    assert WeatherService.make_cache_key(-0.001, 0.001) == (0.0, 0.0)
    assert WeatherService.make_cache_key(37.5665, 126.9780) == (37.57, 126.98)


# ==============================================================================
# 3. Error Handling & Secret Protection
# ==============================================================================


@pytest.mark.parametrize(
    "placeholder_key",
    [
        "",
        "   ",
        "your_openweathermap_api_key_here",
        "changeme",
    ],
)
@pytest.mark.asyncio
async def test_missing_api_key_raises_503(placeholder_key: str):
    """Missing or placeholder API key raises 503 WEATHER_API_KEY_MISSING."""
    service = WeatherService(api_key_getter=lambda: placeholder_key)
    with pytest.raises(AIException) as exc_info:
        await service.fetch_current_weather(37.5665, 126.9780)
    assert exc_info.value.status_code == 503
    assert exc_info.value.code == "WEATHER_API_KEY_MISSING"

    # Also verify endpoint returns 503
    weather_service._api_key_getter = lambda: placeholder_key
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        resp = await ac.get("/api/v1/weather/current")
    assert resp.status_code == 503
    assert resp.json()["detail"]["code"] == "WEATHER_API_KEY_MISSING"


@pytest.mark.parametrize("status_code", [401, 403])
@pytest.mark.asyncio
async def test_upstream_auth_error_raises_502(status_code: int):
    """Upstream 401 or 403 produces 502 WEATHER_UPSTREAM_AUTH_ERROR."""
    transport = MockTransport(lambda req: Response(status_code, json={"message": "Invalid auth"}))
    service = WeatherService(
        transport=transport,
        api_key_getter=lambda: "bad-key",
    )
    with pytest.raises(AIException) as exc_info:
        await service.fetch_current_weather(37.5665, 126.9780)
    assert exc_info.value.status_code == 502
    assert exc_info.value.code == "WEATHER_UPSTREAM_AUTH_ERROR"

    # Verify endpoint
    weather_service._transport = transport
    weather_service._api_key_getter = lambda: "bad-key"
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        resp = await ac.get("/api/v1/weather/current")
    assert resp.status_code == 502
    assert resp.json()["detail"]["code"] == "WEATHER_UPSTREAM_AUTH_ERROR"


@pytest.mark.asyncio
async def test_upstream_rate_limited_raises_429():
    """Upstream 429 produces 429 WEATHER_RATE_LIMITED."""
    transport = MockTransport(lambda req: Response(429, json={"message": "Rate limit exceeded"}))
    service = WeatherService(
        transport=transport,
        api_key_getter=lambda: "key",
    )
    with pytest.raises(AIException) as exc_info:
        await service.fetch_current_weather(37.5665, 126.9780)
    assert exc_info.value.status_code == 429
    assert exc_info.value.code == "WEATHER_RATE_LIMITED"


@pytest.mark.parametrize(
    "exception_cls",
    [httpx.ReadTimeout, httpx.ConnectTimeout],
)
@pytest.mark.asyncio
async def test_upstream_timeout_raises_504(exception_cls):
    """Upstream timeout (ReadTimeout/ConnectTimeout) produces 504 WEATHER_UPSTREAM_TIMEOUT."""
    def timeout_handler(req: Request):
        raise exception_cls("Connection timed out", request=req)

    transport = MockTransport(timeout_handler)
    service = WeatherService(
        transport=transport,
        api_key_getter=lambda: "key",
    )
    with pytest.raises(AIException) as exc_info:
        await service.fetch_current_weather(37.5665, 126.9780)
    assert exc_info.value.status_code == 504
    assert exc_info.value.code == "WEATHER_UPSTREAM_TIMEOUT"

    # Verify endpoint
    weather_service._transport = transport
    weather_service._api_key_getter = lambda: "key"
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        resp = await ac.get("/api/v1/weather/current")
    assert resp.status_code == 504
    assert resp.json()["detail"]["code"] == "WEATHER_UPSTREAM_TIMEOUT"


def _make_server_error_handler(kind: str):
    if kind == "500":
        return lambda req: Response(500, json={"message": "Internal Server Error"})
    elif kind == "502":
        return lambda req: Response(502, text="Bad Gateway")
    elif kind == "503":
        return lambda req: Response(503, text="Service Unavailable")
    elif kind == "connect_error":
        def _err(req: Request):
            raise httpx.ConnectError("Network is unreachable", request=req)
        return _err
    raise ValueError(f"Unknown kind: {kind}")


@pytest.mark.parametrize(
    "kind",
    ["500", "502", "503", "connect_error"],
)
@pytest.mark.asyncio
async def test_upstream_network_and_server_errors_raise_502(kind: str):
    """Upstream 500/502/503 and ConnectError produce 502 WEATHER_UPSTREAM_ERROR."""
    transport = MockTransport(_make_server_error_handler(kind))
    service = WeatherService(
        transport=transport,
        api_key_getter=lambda: "key",
    )
    with pytest.raises(AIException) as exc_info:
        await service.fetch_current_weather(37.5665, 126.9780)
    assert exc_info.value.status_code == 502
    assert exc_info.value.code == "WEATHER_UPSTREAM_ERROR"


@pytest.mark.parametrize(
    "corrupt_response",
    [
        Response(200, text="not-valid-json{{{"),
        Response(200, json=[]),  # root not dict
        Response(200, json={"weather": [{"main": "Clear"}]}),  # missing main
        Response(200, json={"main": {"temp": 18.0, "feels_like": 17.0, "humidity": 50}, "weather": []}),  # empty weather
        Response(200, json={"main": {"feels_like": 17.0, "humidity": 50}, "weather": [{"main": "Clear"}]}),  # missing temp
        Response(200, json={"main": {"temp": "NaN", "feels_like": 17.0, "humidity": 50}, "weather": [{"main": "Clear"}]}),  # string NaN
        Response(200, json={"main": {"temp": 18.0, "feels_like": "Inf", "humidity": 50}, "weather": [{"main": "Clear"}]}),  # string Inf
        Response(200, json={"main": {"temp": 18.0, "feels_like": 17.0, "humidity": 105}, "weather": [{"main": "Clear"}]}),  # humidity > 100
        Response(200, json={"main": {"temp": 18.0, "feels_like": 17.0, "humidity": -5}, "weather": [{"main": "Clear"}]}),  # humidity < 0
        Response(200, json={"main": {"temp": 18.0, "feels_like": 17.0, "humidity": "invalid"}, "weather": [{"main": "Clear"}]}),  # invalid humidity type
        Response(200, json={"main": {"temp": 18.0, "feels_like": 17.0, "humidity": 50}, "weather": [{"main": "  "}]}),  # empty weather_condition
    ],
)
@pytest.mark.asyncio
async def test_upstream_corrupt_payload_raises_502(corrupt_response):
    """Malformed JSON, missing fields, non-finite values or out-of-range metrics raise 502."""
    transport = MockTransport(lambda req: corrupt_response)
    service = WeatherService(
        transport=transport,
        api_key_getter=lambda: "key",
    )
    with pytest.raises(AIException) as exc_info:
        await service.fetch_current_weather(37.5665, 126.9780)
    assert exc_info.value.status_code == 502
    assert exc_info.value.code == "WEATHER_UPSTREAM_ERROR"


def test_secret_redaction_helper():
    """_redact_secrets replaces appid parameters and raw secret tokens with [REDACTED]."""
    secret = "super_secret_owm_api_key_9999"
    text1 = f"https://api.openweathermap.org/data/2.5/weather?lat=37&appid={secret}&units=metric"
    redacted1 = _redact_secrets(text1, secret)
    assert secret not in redacted1
    assert "appid=[REDACTED]" in redacted1

    text2 = f"Connection error occurred with key {secret} in payload"
    redacted2 = _redact_secrets(text2, secret)
    assert secret not in redacted2
    assert "[REDACTED]" in redacted2


@pytest.mark.asyncio
async def test_secret_api_key_never_leaked_in_logs_or_response(caplog: pytest.LogCaptureFixture):
    """Verifies secret API key never appears in captured logs or endpoint responses upon failure."""
    secret = "super_secret_owm_api_key_9999"
    caplog.set_level(logging.DEBUG)

    def failing_handler(req: Request):
        raise httpx.ConnectError(f"Failed to connect to {req.url}", request=req)

    transport = MockTransport(failing_handler)
    weather_service._transport = transport
    weather_service._api_key_getter = lambda: secret

    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        resp = await ac.get("/api/v1/weather/current")

    assert resp.status_code == 502
    assert secret not in resp.text
    assert secret not in caplog.text


@pytest.mark.asyncio
async def test_never_returns_fixed_mock_weather_on_failure():
    """The service must NEVER return a fixed 18.5℃ mock weather on failure; an exception is required."""
    transport = MockTransport(lambda req: Response(500, text="Crash"))
    service = WeatherService(
        transport=transport,
        api_key_getter=lambda: "key",
    )
    with pytest.raises(AIException) as exc_info:
        await service.fetch_current_weather(37.5665, 126.9780)
    assert exc_info.value.status_code == 502


# ==============================================================================
# 4. 30-Minute In-Memory Cache
# ==============================================================================


@pytest.mark.asyncio
async def test_cache_hit_within_30_minutes_preserves_timestamps():
    """Cache hit within 30 min (t + 1799s) calls upstream once and preserves original timestamps."""
    clock = FakeClock(1700000000.0)
    call_count = 0

    def handler(req: Request):
        nonlocal call_count
        call_count += 1
        return Response(200, json=make_owm_payload(temp=18.5, dt=1700000000))

    transport = MockTransport(handler)
    service = WeatherService(
        clock=clock,
        transport=transport,
        api_key_getter=lambda: "key",
    )

    # 1. Initial fresh request
    res1 = await service.fetch_current_weather(37.5665, 126.9780)
    assert call_count == 1
    assert res1.cached is False
    assert res1.observed_at == "2023-11-14T22:13:20Z"
    assert res1.fetched_at == "2023-11-14T22:13:20Z"
    assert res1.cache_expires_at == "2023-11-14T22:43:20Z"

    # 2. Advance clock by 1799 seconds (within 30-min window)
    clock.advance(1799.0)
    res2 = await service.fetch_current_weather(37.5665, 126.9780)
    assert call_count == 1  # No new upstream call
    assert res2.cached is True
    # Crucial: original timestamps preserved
    assert res2.observed_at == res1.observed_at
    assert res2.fetched_at == res1.fetched_at
    assert res2.cache_expires_at == res1.cache_expires_at


@pytest.mark.asyncio
async def test_cache_expiration_at_30_minutes():
    """At t + 1800s, cache expires and upstream is called again with cached=False and new fetched_at."""
    clock = FakeClock(1700000000.0)
    call_count = 0

    def handler(req: Request):
        nonlocal call_count
        call_count += 1
        now_epoch = int(clock())
        return Response(200, json=make_owm_payload(temp=18.5, dt=now_epoch))

    transport = MockTransport(handler)
    service = WeatherService(
        clock=clock,
        transport=transport,
        api_key_getter=lambda: "key",
    )

    # Initial request
    res1 = await service.fetch_current_weather(37.5665, 126.9780)
    assert call_count == 1
    assert res1.cached is False
    assert res1.fetched_at == "2023-11-14T22:13:20Z"

    # Advance clock to exactly expiration boundary (1800 seconds later)
    clock.advance(1800.0)

    # Request after expiration -> fresh upstream call
    res2 = await service.fetch_current_weather(37.5665, 126.9780)
    assert call_count == 2
    assert res2.cached is False
    assert res2.fetched_at == "2023-11-14T22:43:20Z"
    assert res2.fetched_at != res1.fetched_at


@pytest.mark.asyncio
async def test_cache_coordinate_rounding():
    """Coordinates within ~1.1km round to same key (cache hit); distant regions miss cache."""
    clock = FakeClock(1700000000.0)
    call_count = 0

    def handler(req: Request):
        nonlocal call_count
        call_count += 1
        return Response(200, json=make_owm_payload(temp=18.5))

    transport = MockTransport(handler)
    service = WeatherService(
        clock=clock,
        transport=transport,
        api_key_getter=lambda: "key",
    )

    # (37.5665, 126.9780) rounds to (37.57, 126.98)
    res1 = await service.fetch_current_weather(37.5665, 126.9780)
    assert call_count == 1
    assert res1.cached is False

    # (37.569, 126.981) also rounds to (37.57, 126.98) -> Cache Hit!
    res2 = await service.fetch_current_weather(37.569, 126.981)
    assert call_count == 1
    assert res2.cached is True

    # Busan (35.18, 129.07) is a different region -> Cache Miss!
    res3 = await service.fetch_current_weather(35.18, 129.07)
    assert call_count == 2
    assert res3.cached is False


@pytest.mark.asyncio
async def test_concurrent_requests_trigger_single_upstream_call():
    """5 concurrent requests for the same coordinates trigger only 1 upstream HTTP call."""
    clock = FakeClock(1700000000.0)
    call_count = 0

    async def async_handler(req: Request):
        nonlocal call_count
        call_count += 1
        # Yield execution to event loop to simulate in-flight concurrency
        await asyncio.sleep(0)
        return Response(200, json=make_owm_payload(temp=18.5))

    transport = MockTransport(async_handler)
    service = WeatherService(
        clock=clock,
        transport=transport,
        api_key_getter=lambda: "key",
    )

    # Execute 5 concurrent requests simultaneously
    results = await asyncio.gather(
        *(service.fetch_current_weather(37.5665, 126.9780) for _ in range(5))
    )

    assert call_count == 1
    assert len(results) == 5
    for r in results:
        assert r.temperature == 18.5

    # At least one was the original fresh fetch, others were cached
    cached_statuses = [r.cached for r in results]
    assert False in cached_statuses
    assert True in cached_statuses


@pytest.mark.asyncio
async def test_error_responses_are_never_cached():
    """Upstream failure must never be cached; subsequent request calls upstream again and succeeds."""
    clock = FakeClock(1700000000.0)
    status_to_return = 500
    call_count = 0

    def handler(req: Request):
        nonlocal call_count
        call_count += 1
        if status_to_return == 500:
            return Response(500, text="Internal Server Error")
        return Response(200, json=make_owm_payload(temp=19.0))

    transport = MockTransport(handler)
    service = WeatherService(
        clock=clock,
        transport=transport,
        api_key_getter=lambda: "key",
    )

    # 1. First call fails
    with pytest.raises(AIException) as exc_info:
        await service.fetch_current_weather(37.5665, 126.9780)
    assert exc_info.value.status_code == 502
    assert call_count == 1
    assert len(service._cache) == 0

    # 2. Fix upstream
    status_to_return = 200

    # 3. Second call at the exact same timestamp must retry upstream immediately
    res = await service.fetch_current_weather(37.5665, 126.9780)
    assert call_count == 2
    assert res.temperature == 19.0
    assert res.cached is False


@pytest.mark.asyncio
async def test_max_cache_size_eviction():
    """When cache exceeds max_cache_size (e.g. 3), adding a 4th entry evicts the oldest entry."""
    clock = FakeClock(1700000000.0)
    call_count = 0

    def handler(req: Request):
        nonlocal call_count
        call_count += 1
        return Response(200, json=make_owm_payload(temp=20.0))

    transport = MockTransport(handler)
    service = WeatherService(
        clock=clock,
        transport=transport,
        max_cache_size=3,
        api_key_getter=lambda: "key",
    )

    # Add 3 distinct coordinate keys
    await service.fetch_current_weather(10.0, 10.0)  # key (10.0, 10.0) - call 1
    await service.fetch_current_weather(20.0, 20.0)  # key (20.0, 20.0) - call 2
    await service.fetch_current_weather(30.0, 30.0)  # key (30.0, 30.0) - call 3
    assert call_count == 3
    assert len(service._cache) == 3

    # Add 4th coordinate -> evicts oldest key (10.0, 10.0)
    await service.fetch_current_weather(40.0, 40.0)  # key (40.0, 40.0) - call 4
    assert call_count == 4
    assert len(service._cache) == 3

    # Query key 1 (10.0, 10.0) again -> evicted, so triggers upstream call 5
    res1 = await service.fetch_current_weather(10.0, 10.0)
    assert call_count == 5
    assert res1.cached is False

    # Query key 4 (40.0, 40.0) -> still in cache, no new upstream call
    res4 = await service.fetch_current_weather(40.0, 40.0)
    assert call_count == 5
    assert res4.cached is True


@pytest.mark.asyncio
async def test_clear_cache():
    """clear_cache empties the cache dictionary and inflight locks."""
    clock = FakeClock()
    transport = MockTransport(lambda req: Response(200, json=make_owm_payload()))
    service = WeatherService(clock=clock, transport=transport, api_key_getter=lambda: "key")
    await service.fetch_current_weather(37.5665, 126.9780)
    assert len(service._cache) == 1
    service.clear_cache()
    assert len(service._cache) == 0
    assert len(service._inflight_locks) == 0


# ==============================================================================
# 5. Continuous 8 Temperature Brackets
# ==============================================================================


@pytest.mark.parametrize(
    "temp,expected_bracket",
    [
        # Exact boundary values
        (28.0, "28℃ 이상 (한여름)"),
        (23.0, "23℃ ~ 27℃ (초여름/늦봄)"),
        (20.0, "20℃ ~ 22℃ (선선한 봄/가을)"),
        (17.0, "17℃ ~ 19℃ (가을/봄)"),
        (12.0, "12℃ ~ 16℃ (환절기 쌀쌀함)"),
        (9.0, "9℃ ~ 11℃ (초겨울/늦가을)"),
        (5.0, "5℃ ~ 8℃ (겨울 시작)"),
        # Decimal gap values & extremes
        (27.95, "23℃ ~ 27℃ (초여름/늦봄)"),
        (22.95, "20℃ ~ 22℃ (선선한 봄/가을)"),
        (19.95, "17℃ ~ 19℃ (가을/봄)"),
        (16.95, "12℃ ~ 16℃ (환절기 쌀쌀함)"),
        (11.95, "9℃ ~ 11℃ (초겨울/늦가을)"),
        (8.95, "5℃ ~ 8℃ (겨울 시작)"),
        (4.95, "4℃ 이하 (한겨울 추위)"),
        (0.0, "4℃ 이하 (한겨울 추위)"),
        (-15.3, "4℃ 이하 (한겨울 추위)"),
        (35.8, "28℃ 이상 (한여름)"),
    ],
)
def test_temperature_brackets_boundaries_and_decimals(temp: float, expected_bracket: str):
    """Verifies that all 8 continuous brackets handle boundaries and decimal gaps accurately."""
    service = WeatherService()
    label, categories = service.get_temperature_bracket(temp)
    assert label == expected_bracket
    assert isinstance(categories, list)
    assert len(categories) > 0


@pytest.mark.asyncio
async def test_temperature_determines_bracket_not_feels_like():
    """Actual temperature (not feels_like) determines temperature_bracket; feels_like is preserved."""
    clock = FakeClock()

    # Case 1: High temp (28.5℃ -> 28+ bracket), low feels_like (10.0℃ -> would be 9-11 bracket)
    payload1 = make_owm_payload(temp=28.5, feels_like=10.0)
    transport1 = MockTransport(lambda req: Response(200, json=payload1))
    service1 = WeatherService(clock=clock, transport=transport1, api_key_getter=lambda: "key")
    res1 = await service1.fetch_current_weather(37.5665, 126.9780)

    assert res1.temperature == 28.5
    assert res1.feels_like == 10.0
    assert res1.temperature_bracket == "28℃ 이상 (한여름)"
    assert "반팔" in res1.recommended_categories

    # Case 2: Low temp (8.0℃ -> 5-8 bracket), high feels_like (30.0℃ -> would be 28+ bracket)
    payload2 = make_owm_payload(temp=8.0, feels_like=30.0)
    transport2 = MockTransport(lambda req: Response(200, json=payload2))
    service2 = WeatherService(clock=clock, transport=transport2, api_key_getter=lambda: "key")
    res2 = await service2.fetch_current_weather(37.5665, 126.9780)

    assert res2.temperature == 8.0
    assert res2.feels_like == 30.0
    assert res2.temperature_bracket == "5℃ ~ 8℃ (겨울 시작)"
    assert "울 코트" in res2.recommended_categories


@pytest.mark.parametrize(
    "invalid_temp",
    [
        float("nan"),
        float("inf"),
        -float("inf"),
        "25.0",
        True,
        False,
        None,
    ],
)
def test_get_temperature_bracket_invalid_inputs(invalid_temp: Any):
    """get_temperature_bracket rejects non-finite, string or boolean values with ValueError."""
    service = WeatherService()
    with pytest.raises(ValueError):
        service.get_temperature_bracket(invalid_temp)


# ==============================================================================
# 6. Review Issue Reproduction & Regression: [P2] Per-Key Lock Cleanup
# ==============================================================================


@pytest.mark.asyncio
async def test_repro_p2_inflight_locks_do_not_accumulate_unboundedly():
    """
    [P2 Reproduction] Requests across 200 distinct coordinates must not leave
    200 lock entries in _inflight_locks after completion.
    """
    clock = FakeClock(1700000000.0)
    transport = MockTransport(lambda req: Response(200, json=make_owm_payload(temp=20.0)))
    service = WeatherService(
        clock=clock,
        transport=transport,
        api_key_getter=lambda: "key",
        max_cache_size=128,
    )

    for i in range(200):
        lat = -80.0 + (i * 0.5)
        lon = -170.0 + (i * 0.5)
        await service.fetch_current_weather(lat, lon)

    assert len(service._cache) == 128
    assert len(service._inflight_locks) == 0


@pytest.mark.asyncio
async def test_repro_p2_inflight_locks_cleaned_up_after_upstream_error():
    """
    [P2 Reproduction] When an upstream call fails, the coordinate lock entry
    must still be removed from _inflight_locks once no waiters remain.
    """
    clock = FakeClock(1700000000.0)
    transport = MockTransport(lambda req: Response(500, text="Server Error"))
    service = WeatherService(
        clock=clock,
        transport=transport,
        api_key_getter=lambda: "key",
    )

    with pytest.raises(AIException):
        await service.fetch_current_weather(37.5665, 126.9780)

    assert len(service._inflight_locks) == 0


@pytest.mark.asyncio
async def test_repro_p2_inflight_locks_retained_for_active_waiters_and_removed_after_last_waiter():
    """
    [P2 Reproduction] While concurrent requests are waiting on the same coordinate key,
    they must share the same lock entry; once the last waiter finishes, the lock entry
    must be removed from _inflight_locks.
    """
    clock = FakeClock(1700000000.0)
    started_event = asyncio.Event()
    release_event = asyncio.Event()
    call_count = 0

    async def gated_handler(req: Request):
        nonlocal call_count
        call_count += 1
        started_event.set()
        await release_event.wait()
        return Response(200, json=make_owm_payload(temp=19.5))

    service = WeatherService(
        clock=clock,
        transport=MockTransport(gated_handler),
        api_key_getter=lambda: "key",
    )
    key = service.make_cache_key(37.5665, 126.9780)

    task1 = asyncio.create_task(service.fetch_current_weather(37.5665, 126.9780))
    await started_event.wait()

    # Start two additional waiters for the same rounded coordinate key
    task2 = asyncio.create_task(service.fetch_current_weather(37.569, 126.981))
    task3 = asyncio.create_task(service.fetch_current_weather(37.5665, 126.9780))
    await asyncio.sleep(0)
    await asyncio.sleep(0)

    # Lock entry must exist while 3 requests (1 active + 2 waiting) are in flight
    assert key in service._inflight_locks

    # Release the upstream response and await all tasks
    release_event.set()
    results = await asyncio.gather(task1, task2, task3)

    assert call_count == 1
    assert len(results) == 3
    assert len(service._inflight_locks) == 0

