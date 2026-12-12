"""관리자 결제 조회(설계 10-18 §8-5, 화면 A8). 읽기만 한다 — 하트를 주는 일은 사용자 상세의 하트 조정이다.

경로 이름은 e2e/area4_extra.py 의 하트 환급 · 구매 금지어에 걸리지 않게 지었다(orders · shortfall · frequent-returns · summary · daily · monthly).
시험 결제(is_test)는 매출 · 그래프 · 못 거둔 하트에서 빠지고(DB 함수), 주문 번호로 직접 찾을 때만 보인다.
주문 번호는 GET 쿼리가 아니라 본문으로 받는다(요청 로그에 남지 않게 — 설계 §14-3 과 같은 이유).
"""
import re
from datetime import date, datetime

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel

from app.admin.billing_repository import AdminBillingRepository
from app.admin.caller import AdminCaller, get_admin_caller
from app.admin.paging import Page, page_query
from app.core import errors
from app.core.time import SEOUL

router = APIRouter(prefix="/billing")

ORDER_RESULTS = 10
# 못 거둔 하트 · 환불이 잦은 계정은 DB 함수가 주는 최대(500줄)를 받아 번호 쪽으로 자른다.
# shortcut: 501번째 줄부터는 안 보인다 — 환불이 그만큼 쌓이면 offset · 건수를 받는 DB 함수로 바꾼다.
REFUND_ROWS = 500
# 구글 주문 번호(GPA.1234-5678-9012-34567) · 애플 거래 번호(숫자). 글자를 좁혀 두면 PostgREST 필터 문법이 끼어들 틈이 없다.
_ORDER = re.compile(r"[A-Za-z0-9._-]{1,64}")


class OrderSearchBody(BaseModel):
    # 제약 없이 받고 핸들러가 직접 검사한다 — 기본 422 가 입력을 되돌리지 않게.
    order: str


def _repo(caller: AdminCaller) -> AdminBillingRepository:
    return AdminBillingRepository(caller.settings.postgrest_url, caller.settings.supabase_service_role_key, caller.client)


def _today() -> date:
    """한국 시간의 오늘(시험에서 덮는다)."""
    return datetime.now(SEOUL).date()


def _order(row: dict) -> dict:
    granted = row["heart_amount"] + row["bonus_hearts"]
    refunded_with_owner = row["status"] == "refunded" and row["profiles"] is not None
    return {
        "id": row["id"], "store": row["store"], "product_id": row["product_id"],
        # 주문 번호는 번호로 찾을 때만 고른다(최근 결제 목록에는 없다).
        **({"store_order_id": row["store_order_id"]} if "store_order_id" in row else {}),
        "status": row["status"], "is_test": row["is_test"], "heart_amount": row["heart_amount"],
        "bonus_hearts": row["bonus_hearts"], "granted_hearts": granted, "clawed_back_hearts": row["clawed_back_hearts"],
        # 계정이 지워진 구매는 회수할 사람이 없어 모자람으로 세지 않는다(refund_store_purchase 와 같은 규칙).
        "shortfall_hearts": granted - (row["clawed_back_hearts"] or 0) if refunded_with_owner else 0,
        "price_krw": row["price_krw"], "purchased_at": row["purchased_at"], "granted_at": row["granted_at"],
        "refunded_at": row["refunded_at"],
        "profile": None if row["profiles"] is None else {"id": row["profiles"]["id"], "nickname": row["profiles"]["nickname"]},
    }


def _day(row: dict) -> dict:
    return {"date": row["day"], "revenue_krw": row["revenue_krw"], "order_count": row["order_count"],
            "refunded_krw": row["refunded_krw"]}


@router.post("/orders/search")
async def search_orders(body: OrderSearchBody, caller: AdminCaller = Depends(get_admin_caller)) -> dict:
    order = body.order.strip()
    if not _ORDER.fullmatch(order):
        raise HTTPException(status_code=422, detail=errors.INVALID_INPUT)
    return {"items": [_order(row) for row in await _repo(caller).find_orders(order, ORDER_RESULTS)]}


@router.get("/recent")
async def get_recent(page: Page = Depends(page_query), caller: AdminCaller = Depends(get_admin_caller)) -> dict:
    """최근 결제(시험 결제 제외) — 누가(닉네임 · 프로필 id) 무엇을 샀는지. 주문 번호는 싣지 않는다."""
    rows, total = await _repo(caller).recent_orders(page)
    return page.body([_order(row) for row in rows], total)


@router.get("/shortfall")
async def get_shortfall(page: Page = Depends(page_query), caller: AdminCaller = Depends(get_admin_caller)) -> dict:
    rows = await _repo(caller).billing_shortfall(REFUND_ROWS)
    return page.body(page.cut(rows), len(rows))


@router.get("/frequent-returns")
async def get_frequent_returns(page: Page = Depends(page_query), caller: AdminCaller = Depends(get_admin_caller)) -> dict:
    """환불이 잦은 계정(경로 이름은 금지어 'refund' 를 피했다)."""
    rows = await _repo(caller).billing_returned_accounts(REFUND_ROWS)
    return page.body(page.cut(rows), len(rows))


@router.get("/daily")
async def get_daily(days: int = Query(30, ge=1, le=90), caller: AdminCaller = Depends(get_admin_caller)) -> dict:
    return {"days": [_day(row) for row in await _repo(caller).billing_daily(days)]}


_STORE_KEYS = {"play_store": "google", "app_store": "apple"}


def _month_keys(today: date, months: int) -> list[str]:
    """이번 달까지 months 개의 'YYYY-MM', 오래된 순."""
    last = today.year * 12 + today.month - 1
    return [f"{index // 12}-{index % 12 + 1:02d}" for index in range(last - months + 1, last + 1)]


def _empty_month(key: str) -> dict:
    return {"month": key, "revenue_krw": 0, "order_count": 0, "refunded_krw": 0,
            "google": {"revenue_krw": 0, "order_count": 0}, "apple": {"revenue_krw": 0, "order_count": 0}}


def _monthly(keys: list[str], rows: list[dict]) -> list[dict]:
    """구매 줄을 한국 시간 구매 달로 묶는다.
    shortcut: admin_billing_daily 와 같은 규칙(is_test 제외 · granted=매출 · refunded=환불)을 따로 적용
    (supabase/migrations/20261018120000_admin_users_billing.sql:111) — 규칙을 바꾸면 둘 다, 건수가 많아지면 DB 함수로."""
    months = {key: _empty_month(key) for key in keys}
    for row in rows:
        month = months.get(f"{datetime.fromisoformat(row['purchased_at']).astimezone(SEOUL):%Y-%m}")
        if month is None:
            continue
        if row["status"] == "refunded":
            month["refunded_krw"] += row["price_krw"]
            continue
        for bucket in (month, month[_STORE_KEYS[row["store"]]]):
            bucket["revenue_krw"] += row["price_krw"]
            bucket["order_count"] += 1
    return list(months.values())


@router.get("/monthly")
async def get_monthly(months: int = Query(12, ge=1, le=24), caller: AdminCaller = Depends(get_admin_caller)) -> dict:
    """한국 시간 달별 매출(이번 달은 오늘까지), 오래된 순으로 정확히 months 줄 — 합계와 구글 · 애플 금액/건수. 숫자만."""
    keys = _month_keys(_today(), months)
    first = datetime.strptime(keys[0], "%Y-%m").replace(tzinfo=SEOUL)
    return {"months": _monthly(keys, await _repo(caller).real_purchases_since(first))}


@router.get("/summary")
async def get_summary(caller: AdminCaller = Depends(get_admin_caller)) -> dict:
    """한국 시간 이번 달 1일부터 오늘까지의 합(= 오늘의 일수만큼 그래프 함수를 불러 더한다). 숫자만 — 문구는 화면 몫."""
    today = _today()
    rows = await _repo(caller).billing_daily(today.day)
    return {"month": f"{today:%Y-%m}", "revenue_krw": sum(r["revenue_krw"] for r in rows),
            "order_count": sum(r["order_count"] for r in rows), "refunded_krw": sum(r["refunded_krw"] for r in rows)}
