"""관리자 탈퇴 사유 집계(12-12 사용자 「웹 페이지에도 탈퇴사유 바로 볼 수 있으면 좋겠어 집계 내고 싶어서」). 읽기만 한다.

경로는 /admin/leave-reasons — 관리자 경로에 'withdraw' 를 쓰지 않는다(tests/admin/test_admin_route_names.py).
표에 사람을 가리킬 칸이 없어 응답에도 없다. 숫자 · 날짜 · 기타 글만 — 문구는 화면 몫.
"""
from datetime import datetime, timedelta

from fastapi import APIRouter, Depends, HTTPException, Query

from app.account.leave_reason import LEAVE_REASONS
from app.admin.caller import AdminCaller, get_admin_caller
from app.admin.repository import AdminRepository
from app.core import errors
from app.core.deps import get_now
from app.core.postgrest import read_all_pages
from app.core.time import SEOUL

router = APIRouter(prefix="/leave-reasons")

PERIODS = (30, 90)
OTHERS_SHOWN = 50


class LeaveReasonRepository(AdminRepository):

    async def leave_reasons(self, since: str | None) -> list[dict]:
        """since(한국 날짜 'YYYY-MM-DD') 이후 줄 전부, 없으면 처음부터. PostgREST max_rows 에 잘리지 않게 read_all_pages(id keyset)."""
        since_filter = {"withdrawn_on": f"gte.{since}"} if since else {}
        return await read_all_pages(lambda page: self._rows("withdrawal_reasons", {
            "select": "id,reason,other_text,withdrawn_on", **since_filter, **page,
        }), "id")


def _summary(rows: list[dict]) -> dict:
    """shortcut: 줄을 다 읽어 파이썬에서 센다(달별 매출과 같다) — 탈퇴가 수만 건이 되면 DB 함수로."""
    counts = dict.fromkeys((*LEAVE_REASONS, None), 0)
    for row in rows:
        counts[row["reason"]] += 1
    written = sorted((r for r in rows if r["other_text"]), key=lambda r: r["withdrawn_on"], reverse=True)
    return {
        "total": len(rows), "chosen": len(rows) - counts[None],
        "reasons": [{"reason": reason, "count": count} for reason, count in counts.items()],
        "others": [{"withdrawn_on": r["withdrawn_on"], "text": r["other_text"]} for r in written[:OTHERS_SHOWN]],
    }


@router.get("")
async def get_leave_reasons(days: int | None = Query(None), now: datetime = Depends(get_now),
                            caller: AdminCaller = Depends(get_admin_caller)) -> dict:
    """days = 30 · 90(오늘 포함 한국 날짜로 그만큼) · 없음(전체).

    previous_total = 바로 앞 같은 길이 기간의 줄 수(전체면 null). 두 기간을 한 번에 읽어 날짜 글자로 나눈다.
    """
    if days is not None and days not in PERIODS:
        raise HTTPException(status_code=422, detail=errors.INVALID_INPUT)
    repo = LeaveReasonRepository(caller.settings.postgrest_url, caller.settings.supabase_service_role_key, caller.client)
    if not days:
        return {**_summary(await repo.leave_reasons(None)), "previous_total": None}
    start = now.astimezone(SEOUL).date() - timedelta(days=days - 1)
    rows = await repo.leave_reasons(f"{start - timedelta(days=days)}")
    current = [r for r in rows if r["withdrawn_on"] >= f"{start}"]
    return {**_summary(current), "previous_total": len(rows) - len(current)}
