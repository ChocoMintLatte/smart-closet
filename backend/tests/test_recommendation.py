from datetime import datetime
import pytest
from app.models.clothes import Clothes
from app.services.recommendation_engine import recommendation_engine


def test_color_harmony_tone_on_tone():
    score, harmony_type, reason = recommendation_engine.evaluate_color_harmony("Navy", "SkyBlue")
    assert score == 40
    assert "톤온톤" in harmony_type


def test_color_harmony_neutral():
    score, harmony_type, reason = recommendation_engine.evaluate_color_harmony("White", "Black")
    assert score == 38
    assert "뉴트럴" in harmony_type


def test_temperature_brackets():
    # Summer weather test
    score_summer, advice_summer = recommendation_engine.evaluate_season_temperature("여름", 29.0)
    assert score_summer == 40

    # Winter clothing in hot weather should have low score
    score_winter, advice_winter = recommendation_engine.evaluate_season_temperature("겨울", 29.0)
    assert score_winter < 20


def test_pair_recommendation_filtering():
    now = datetime.utcnow()
    top = Clothes(
        clothes_id=1,
        user_id=1,
        category="상의",
        sub_category="스트라이프 셔츠",
        color="Navy",
        season="봄/가을",
        style_tags="캐주얼,미니멀",
        image_url="/test.jpg",
        created_at=now,
    )
    bottom = Clothes(
        clothes_id=2,
        user_id=1,
        category="하의",
        sub_category="와이드 슬랙스",
        color="Beige",
        season="사계절",
        style_tags="미니멀",
        image_url="/test2.jpg",
        created_at=now,
    )
    same_top = Clothes(
        clothes_id=3,
        user_id=1,
        category="상의",
        sub_category="후드티",
        color="Gray",
        season="가을",
        style_tags="스트릿",
        image_url="/test3.jpg",
        created_at=now,
    )

    result = recommendation_engine.recommend_pairs_for_item(top, [top, bottom, same_top])
    assert len(result.recommended_items) == 1
    assert result.recommended_items[0].item.clothes_id == 2
    assert "보색" in result.recommended_items[0].harmony_type or "뉴트럴" in result.recommended_items[0].harmony_type
