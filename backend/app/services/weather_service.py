from typing import Tuple, List, Dict
import httpx
from app.core.config import settings
from app.schemas.weather import WeatherCurrentResponse


# 표준 기온별 옷차림 가이드 브라켓
TEMPERATURE_BRACKETS = [
    (28.0, 100.0, "28℃ 이상 (한여름)", ["반팔", "민소매", "반바지", "린넨 셔츠", "샌들"]),
    (23.0, 27.9, "23℃ ~ 27℃ (초여름/늦봄)", ["반팔", "얇은 셔츠", "면바지", "반바지"]),
    (20.0, 22.9, "20℃ ~ 22℃ (선선한 봄/가을)", ["긴팔 티", "블라우스", "슬랙스", "얇은 가디건"]),
    (17.0, 19.9, "17℃ ~ 19℃ (가을/봄)", ["얇은 니트", "맨투맨", "가디건", "청바지"]),
    (12.0, 16.9, "12℃ ~ 16℃ (환절기 쌀쌀함)", ["자켓", "가디건", "야상", "청바지", "슬랙스"]),
    (9.0, 11.9, "9℃ ~ 11℃ (초겨울/늦가을)", ["트렌치코트", "자켓", "도톰한 니트", "기모바지"]),
    (5.0, 8.9, "5℃ ~ 8℃ (겨울 시작)", ["울 코트", "가죽 자켓", "히트텍", "니트"]),
    (-100.0, 4.9, "4℃ 이하 (한겨울 추위)", ["롱패딩", "숏패딩", "두꺼운 코트", "목도리", "기모 의류"]),
]


class WeatherService:
    def get_temperature_bracket(self, temp: float) -> Tuple[str, List[str]]:
        for min_t, max_t, name, categories in TEMPERATURE_BRACKETS:
            if min_t <= temp <= max_t:
                return name, categories
        return "보통", ["티셔츠", "청바지"]

    async def fetch_current_weather(
        self, lat: float = 37.5665, lon: float = 126.9780
    ) -> WeatherCurrentResponse:
        """
        Fetches current weather using OpenWeatherMap API.
        If API key is missing or request fails, returns a realistic seasonal mock for seamless local testing.
        """
        if settings.OPENWEATHER_API_KEY:
            try:
                url = "https://api.openweathermap.org/data/2.5/weather"
                params = {
                    "lat": lat,
                    "lon": lon,
                    "appid": settings.OPENWEATHER_API_KEY,
                    "units": "metric",
                    "lang": "kr",
                }
                async with httpx.AsyncClient(timeout=5.0) as client:
                    resp = await client.get(url, params=params)
                    if resp.status_code == 200:
                        data = resp.json()
                        temp = float(data["main"]["temp"])
                        feels_like = float(data["main"]["feels_like"])
                        cond = data["weather"][0]["main"]
                        desc = data["weather"][0]["description"]
                        humidity = int(data["main"]["humidity"])
                        wind = float(data["wind"]["speed"])

                        bracket_name, rec_cats = self.get_temperature_bracket(temp)
                        return WeatherCurrentResponse(
                            temperature=temp,
                            feels_like=feels_like,
                            weather_condition=cond,
                            description=desc,
                            humidity=humidity,
                            wind_speed=wind,
                            temperature_bracket=bracket_name,
                            recommended_categories=rec_cats,
                        )
            except Exception:
                pass

        # Fallback Mock (Seoul Spring/Fall pleasant weather: 18.5℃)
        temp = 18.5
        feels_like = 18.0
        bracket_name, rec_cats = self.get_temperature_bracket(temp)
        return WeatherCurrentResponse(
            temperature=temp,
            feels_like=feels_like,
            weather_condition="Clear",
            description="맑음 (로컬 개발 모드)",
            humidity=55,
            wind_speed=2.1,
            temperature_bracket=bracket_name,
            recommended_categories=rec_cats,
        )


weather_service = WeatherService()
