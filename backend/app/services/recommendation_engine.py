from typing import List, Dict, Tuple, Optional
from app.models.clothes import Clothes
from app.schemas.clothes import ClothesResponse
from app.schemas.recommendation import (
    RecommendedOutfit,
    RecommendedPairItem,
    PairRecommendationResponse,
)

# 색상별 조화 매트릭스 (기본 추천 룰)
NEUTRALS = {"Black", "White", "Gray", "Charcoal"}

HARMONY_RULES: Dict[str, Dict[str, List[str]]] = {
    "Navy": {
        "tone_on_tone": ["SkyBlue", "Blue"],
        "complementary": ["Beige", "Brown", "Khaki"],
        "monochrome": ["Navy"],
    },
    "Beige": {
        "tone_on_tone": ["Brown", "White"],
        "complementary": ["Navy", "Blue", "Charcoal"],
        "monochrome": ["Beige"],
    },
    "Khaki": {
        "tone_on_tone": ["Green", "Beige"],
        "complementary": ["Navy", "Charcoal", "Black"],
        "monochrome": ["Khaki"],
    },
    "Blue": {
        "tone_on_tone": ["SkyBlue", "Navy"],
        "complementary": ["Brown", "Beige"],
        "monochrome": ["Blue"],
    },
    "Brown": {
        "tone_on_tone": ["Beige"],
        "complementary": ["Navy", "SkyBlue", "Green"],
        "monochrome": ["Brown"],
    },
}


class RecommendationEngine:
    def evaluate_color_harmony(self, color1: str, color2: str) -> Tuple[int, str, str]:
        """
        Calculates color harmony score (0-40) and returns harmony type and reason.
        """
        # Standardize color keys case-insensitively
        c1 = next((k for k in list(HARMONY_RULES.keys()) + list(NEUTRALS) if k.lower() == (color1 or "").lower()), color1)
        c2 = next((k for k in list(HARMONY_RULES.keys()) + list(NEUTRALS) if k.lower() == (color2 or "").lower()), color2)

        if c1 in NEUTRALS or c2 in NEUTRALS:
            return 38, "모노크롬 / 뉴트럴 조화", f"{c1}과 {c2}의 실패 없는 깔끔하고 세련된 뉴트럴 조합입니다."

        rules1 = HARMONY_RULES.get(c1, {})
        tone_on_tone_list = [x.lower() for x in rules1.get("tone_on_tone", [])]
        comp_list = [x.lower() for x in rules1.get("complementary", [])]

        if c2.lower() in tone_on_tone_list:
            return 40, "톤온톤 (Tone-on-tone)", f"{c1}과 {c2}의 은은하고 안정감 있는 톤온톤 스타일링입니다."
        if c2.lower() in comp_list:
            return 39, "포인트 보색 조화", f"{c1}과 {c2}의 대비를 활용한 트렌디한 포인트 코디입니다."
        if c1.lower() == c2.lower():
            return 35, "셋업 / 원톤 조화", f"상하의 {c1} 통일감으로 깔끔한 실루엣을 연출합니다."

        return 28, "캐주얼 매칭", f"{c1}과 {c2}의 자연스러운 데일리 조합입니다."

    def evaluate_season_temperature(self, season: str, temp: float) -> Tuple[int, str]:
        """
        Calculates season/temperature suitability score (0-40).
        """
        s = season or "사계절"
        if s == "사계절":
            return 35, "사계절 무난하게 착용 가능한 아이템입니다."

        if temp >= 24.0:
            if "여름" in s:
                return 40, "더운 날씨에 시원하게 입기 최적입니다."
            elif "겨울" in s:
                return 5, "현재 기온에 입기에는 너무 더울 수 있습니다."
        elif 12.0 <= temp < 24.0:
            if "봄" in s or "가을" in s:
                return 40, "현재 선선한 환절기 날씨에 가장 잘 어울립니다."
        else:  # temp < 12.0
            if "겨울" in s or "가을" in s:
                return 40, "쌀쌀하거나 추운 날씨에 체온 유지를 돕습니다."
            elif "여름" in s:
                return 5, "현재 기온에는 보온성이 부족합니다."

        return 30, "현재 날씨에 적절한 계절감입니다."

    def recommend_today_outfits(
        self, clothes_list: List[Clothes], temp: float, weather_condition: str = "Clear"
    ) -> List[RecommendedOutfit]:
        """
        Generates best outfit combinations from user's clothes according to weather and color harmony.
        """
        tops = [c for c in clothes_list if c.category == "상의"]
        bottoms = [c for c in clothes_list if c.category == "하의"]
        outers = [c for c in clothes_list if c.category == "아우터"]
        shoes = [c for c in clothes_list if c.category == "신발"]

        candidates = []

        # Try matching top + bottom (+ optional outer if cold)
        needs_outer = temp < 18.0

        for top in tops:
            for bottom in bottoms:
                color_score, harmony_type, harmony_reason = self.evaluate_color_harmony(
                    top.color or "Black", bottom.color or "Black"
                )
                temp_score_top, temp_advice = self.evaluate_season_temperature(top.season or "사계절", temp)
                temp_score_bot, _ = self.evaluate_season_temperature(bottom.season or "사계절", temp)
                avg_temp_score = (temp_score_top + temp_score_bot) // 2

                chosen_outer = None
                outer_bonus = 10
                if needs_outer and outers:
                    # pick best outer
                    chosen_outer = outers[0]

                chosen_shoe = shoes[0] if shoes else None

                total_score = min(100, color_score + avg_temp_score + outer_bonus)

                title = f"{harmony_type} {top.sub_category or '상의'} & {bottom.sub_category or '하의'} 룩"
                candidates.append(
                    RecommendedOutfit(
                        title=title,
                        match_score=total_score,
                        color_harmony=harmony_reason,
                        temperature_advice=temp_advice,
                        top=ClothesResponse.model_validate(top),
                        bottom=ClothesResponse.model_validate(bottom),
                        outer=ClothesResponse.model_validate(chosen_outer) if chosen_outer else None,
                        shoes=ClothesResponse.model_validate(chosen_shoe) if chosen_shoe else None,
                    )
                )

        # Sort by match_score descending
        candidates.sort(key=lambda x: x.match_score, reverse=True)
        return candidates[:5]

    def recommend_pairs_for_item(
        self, target_item: Clothes, closet: List[Clothes]
    ) -> PairRecommendationResponse:
        """
        Finds matching items in user's closet for a specific selected item.
        """
        results = []
        target_cat = target_item.category

        # Match with opposite categories (e.g. TOP -> BOTTOM & OUTER)
        for item in closet:
            if item.clothes_id == target_item.clothes_id:
                continue

            # Prioritize complementary categories
            is_compatible = False
            if target_cat == "상의" and item.category in ["하의", "아우터"]:
                is_compatible = True
            elif target_cat == "하의" and item.category in ["상의", "신발"]:
                is_compatible = True
            elif target_cat == "아우터" and item.category in ["상의", "하의"]:
                is_compatible = True
            elif target_cat not in ["상의", "하의", "아우터"]:
                is_compatible = True

            if not is_compatible:
                continue

            color_score, harmony_type, reason = self.evaluate_color_harmony(
                target_item.color or "Black", item.color or "Black"
            )

            # Style tag bonus
            style_bonus = 0
            if target_item.style_tags and item.style_tags:
                t_tags = set([t.strip() for t in target_item.style_tags.split(",")])
                i_tags = set([t.strip() for t in item.style_tags.split(",")])
                if t_tags.intersection(i_tags):
                    style_bonus = 15

            total_score = min(100, int((color_score / 40.0) * 70) + 15 + style_bonus)

            results.append(
                RecommendedPairItem(
                    item=ClothesResponse.model_validate(item),
                    harmony_type=harmony_type,
                    score=total_score,
                    reason=reason,
                )
            )

        results.sort(key=lambda x: x.score, reverse=True)

        return PairRecommendationResponse(
            target_item=ClothesResponse.model_validate(target_item),
            recommended_items=results[:8],
        )


recommendation_engine = RecommendationEngine()
