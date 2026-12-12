"""포춘쿠키 표(fortune_messages · fortune_openings)와 깨기 함수 open_fortune_cookie 를 PostgREST 로 부른다."""
from datetime import date
from uuid import UUID

from app.core.postgrest import PostgrestRepository


class FortuneRepository(PostgrestRepository):
    async def fetch_active_ids(self) -> list[int]:
        response = await self._get("fortune_messages", {"select": "id", "active": "is.true", "order": "id.asc"})
        response.raise_for_status()
        return [row["id"] for row in response.json()]

    async def fetch_recent(self, profile_id: UUID, limit: int) -> list[dict]:
        """최근 기록부터(day 내림차순) message_id · day · place · time_label."""
        response = await self._get("fortune_openings", {
            "select": "message_id,day,place,time_label", "profile_id": f"eq.{profile_id}",
            "order": "day.desc", "limit": str(limit),
        })
        response.raise_for_status()
        return response.json()

    async def fetch_message(self, message_id: int) -> dict:
        response = await self._get("fortune_messages", {"select": "headline,body", "id": f"eq.{message_id}"})
        response.raise_for_status()
        return response.json()[0]

    async def open(self, profile_id: UUID, day: date, message_id: int, place: str, time_label: str) -> dict:
        """그날 첫 번이면 기록 + 하트 1개(granted true), 이미 있으면 그 기록(granted false)."""
        response = await self._post("rpc/open_fortune_cookie", {
            "p_profile_id": str(profile_id), "p_day": day.isoformat(), "p_message_id": message_id,
            "p_place": place, "p_time_label": time_label,
        })
        response.raise_for_status()
        return response.json()[0]
