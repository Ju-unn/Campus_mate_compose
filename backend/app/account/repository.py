"""탈퇴 · 정리 배치 · 16e 계정 화면이 부르는 Supabase 세 곳(PostgREST · auth admin · Storage)의 출입구.

전부 service_role 키다. 응답 · 로그에 이메일 · 해시 · 파일 경로를 싣지 않는다 — 부르는 쪽은 profile_id 와 건수만 본다.
"""
from datetime import date, datetime
from uuid import UUID

import httpx

from app.core.http import raise_for_status
from app.core.postgrest import PostgrestRepository
from app.settings import Settings


class AccountRepository(PostgrestRepository):

    async def fetch_school_email_claim(self, profile_id: UUID | str) -> dict | None:
        """그 사람의 학교 메일 인증 기록(school_email_claims) — 해시(bytea 리터럴)와 키 버전. 없으면 None(인증 전).
        읽기 실패는 예외로 올린다."""
        response = await self._get("school_email_claims", params={
            "profile_id": f"eq.{profile_id}", "select": "school_email_hmac,key_version",
        })
        raise_for_status(response)
        rows = response.json()
        return rows[0] if rows else None

    async def fetch_graduate_claim(self, profile_id: UUID | str) -> dict | None:
        """졸업생 인증으로 통과한 사람의 학번 해시(bytea 리터럴)와 키 버전 — 학교 메일 claims 가 없는 졸업생의 탈퇴 재가입 제한 해시.
        학번을 넣지 않고 승인된 사람은 해시가 없어 None 이다. 읽기 실패는 예외로 올린다."""
        response = await self._get("graduate_verification_requests", params={
            "profile_id": f"eq.{profile_id}", "status": "eq.approved", "student_hmac": "not.is.null",
            "select": "student_hmac,key_version", "limit": "1",
        })
        raise_for_status(response)
        rows = response.json()
        return rows[0] if rows else None

    async def has_open_graduate_request(self, profile_id: UUID | str) -> bool:
        """심사 중인 졸업생 신청이 있는가. 읽기 실패는 예외로 올린다(부르는 쪽이 지우지 않고 건너뛴다)."""
        response = await self._get("graduate_verification_requests", params={
            "profile_id": f"eq.{profile_id}", "status": "eq.pending", "select": "id", "limit": "1",
        })
        raise_for_status(response)
        return bool(response.json())

    async def withdraw(self, profile_id: UUID | str, email_hmac: str | None, key_version: int) -> None:
        """상태 · withdrawn_at · 재가입 제한을 한 트랜잭션에서(SQL `withdraw_account`, 멱등).

        email_hmac 은 PostgREST 의 bytea 리터럴(`\\x…`) 그대로다. None 이면 JSON null 이고, DB 함수는 재가입 제한을
        남기지 않는다(20261008040000 — 학교 메일 인증 전 계정)."""
        response = await self._post("rpc/withdraw_account", json={
            "p_profile_id": str(profile_id), "p_email_hmac": email_hmac, "p_key_version": key_version,
        })
        raise_for_status(response)

    async def add_leave_reason(self, reason: str | None, other_text: str | None, withdrawn_on: date) -> None:
        """탈퇴 사유 한 줄(withdrawal_reasons). profile id 는 일부러 싣지 않는다 — 익명 보관(12-12)."""
        response = await self._post("withdrawal_reasons", json={
            "reason": reason, "other_text": other_text, "withdrawn_on": withdrawn_on.isoformat(),
        }, prefer="return=minimal")
        raise_for_status(response)

    async def delete_push_tokens(self, profile_id: UUID | str) -> None:
        response = await self._delete("push_tokens", params={"profile_id": f"eq.{profile_id}"})
        raise_for_status(response)

    # 정리 배치 ----------------------------------------------------------------
    async def fetch_withdrawn_before(self, cutoff: datetime, limit: int) -> list[str]:
        """cutoff 전에 탈퇴한 사람. 오래된 사람부터 — 한 번에 다 못 지우면 밀린 사람이 먼저다."""
        response = await self._get("profiles", params={
            "status": "eq.withdrawn", "withdrawn_at": f"lt.{cutoff.isoformat()}",
            "select": "id", "order": "withdrawn_at.asc", "limit": limit,
        })
        raise_for_status(response)
        return [row["id"] for row in response.json()]

    async def list_unverified_accounts(self, older_than_days: int, limit: int) -> list[str]:
        """가입 뒤 그 일수가 지나도록 학교 메일 확인(school_email_verified_at)을 안 한 프로필 id.
        SQL `list_unverified_accounts(p_older_than_days, p_limit)` 가 고른다(소셜 로그인 전환)."""
        response = await self._post("rpc/list_unverified_accounts", json={
            "p_older_than_days": older_than_days, "p_limit": limit,
        })
        raise_for_status(response)
        return [row["id"] for row in response.json()]

    async def is_still_unverified(self, profile_id: str) -> bool:
        """지우기 직전 재확인. 프로필이 있고 school_email_verified_at 이 NULL 이며 심사 중인 졸업생 신청이 없을 때만 True.
        행이 없어도 False 다(확인할 수 없으면 지우지 않는다). 읽기 실패는 예외로 올린다.
        신청 중인 졸업생은 학교 메일이 없어 승인 전까지 이 조건에 걸린다 — 후보 목록(SQL)이 이미 거르지만 그 뒤에 신청이 들어오는 경쟁을 막는다."""
        response = await self._get("profiles", params={"id": f"eq.{profile_id}", "select": "school_email_verified_at"})
        raise_for_status(response)
        rows = response.json()
        if not rows or rows[0].get("school_email_verified_at") is not None:
            return False
        return not await self.has_open_graduate_request(profile_id)

    async def has_profile(self, profile_id: str) -> bool:
        """임시 이메일 계정 잔여물을 지우기 직전 재확인. 읽기 실패는 예외로 올린다(부르는 쪽이 건너뛴다)."""
        response = await self._get("profiles", params={"id": f"eq.{profile_id}", "select": "id"})
        raise_for_status(response)
        return bool(response.json())

    async def _delete_counted(self, table: str, params: dict) -> int:
        """지운 행 수. 작은 칸 하나만 돌려받아 센다(PostgrestRepository._delete 는 Prefer 를 받지 않는다)."""
        response = await self._client.delete(
            f"{self._postgrest_url}/{table}", params=params,
            headers=self._with_prefer("return=representation"),
        )
        raise_for_status(response)
        return len(response.json())

    async def delete_reports_before(self, cutoff: datetime) -> int:
        # ERD_DECISIONS §11-23: 처리(조치 · 기각)가 끝난 시각에서 1년이다. 열린 신고는 resolved_at 이
        # null 이라(reports_status_pair) `lt.` 에 걸리지 않고 남는다.
        # ponytail: resolved_at 인덱스 없음(created_at 인덱스는 옛 기준) — 신고가 수만 건이면 인덱스 마이그레이션.
        return await self._delete_counted("reports", {
            "resolved_at": f"lt.{cutoff.isoformat()}", "select": "id",
        })

    async def delete_inquiries_before(self, answered_cutoff: datetime, unanswered_cutoff: datetime) -> int:
        # 답한 문의는 답변 완료 시각(answered_at)이 answered_cutoff 전이면, 답하지 않은 문의(answered_at null —
        # inquiries_status_pair)는 접수 시각(created_at)이 unanswered_cutoff 전이면 지운다. 한 요청이라 센 수가 한 번에 나온다.
        # ponytail: answered_at 인덱스 없음 — 문의가 수만 건이면 부분 인덱스 마이그레이션.
        answered, unanswered = answered_cutoff.isoformat(), unanswered_cutoff.isoformat()
        return await self._delete_counted("inquiries", {
            "or": f"(answered_at.lt.{answered},and(answered_at.is.null,created_at.lt.{unanswered}))", "select": "id",
        })

    async def delete_phone_verifications_before(self, cutoff: datetime) -> int:
        # 보낸 시각(sent_at)에서 30일. 한도는 오늘(한국 시간)만 세고 인증은 30분이면 끝나서, 남겨 둘 까닭이 없다.
        # ponytail: 인증번호 없는 줄(in_use 시도)까지 지우려 부분 인덱스(sent_at, 보낸 줄만)를 못 탄다 — 줄이 수십만이면 인덱스 마이그레이션.
        return await self._delete_counted("phone_verifications", {
            "sent_at": f"lt.{cutoff.isoformat()}", "select": "id",
        })

    async def delete_signup_blocks_before(self, now: datetime) -> int:
        # infinity(정지 중 탈퇴)는 어떤 시각보다도 크다 — 이 조건으로는 지워지지 않는다.
        return await self._delete_counted("signup_blocks", {
            "blocked_until": f"lt.{now.isoformat()}", "select": "key_version",
        })

    # 16e 계정 화면 ------------------------------------------------------------
    async def fetch_account(self, profile_id: UUID | str) -> dict:
        response = await self._get("profiles", params={
            "id": f"eq.{profile_id}", "select": "birth_year,created_at,universities(name)",
        })
        raise_for_status(response)
        return response.json()[0]

    async def fetch_private(self, profile_id: UUID | str) -> dict:
        """카톡 아이디. 행이 없어도(학생증 제거 뒤 04-1 전) 500 을 내지 않는다. 실명은 읽지 않는다(10-17)."""
        return await self._read_private(profile_id, ("kakao_id",))

    async def count_contact_blocks_not_on(self, key_version: int) -> int:
        response = await self._client.get(
            f"{self._postgrest_url}/contact_blocks",
            params={"key_version": f"neq.{key_version}", "select": "owner_id", "limit": 1},
            headers=self._with_prefer("count=exact"),
        )
        raise_for_status(response)
        # Content-Range: 0-0/12 (없으면 */0) — 전체 건수는 / 뒤다.
        return int(response.headers["content-range"].rsplit("/", 1)[1])


class SupabaseAdmin:
    """auth admin(GoTrue) · Storage 호출. 둘 다 PostgREST 가 아니라 따로 둔다."""

    def __init__(self, settings: Settings, client: httpx.AsyncClient):
        self._auth_url = settings.auth_url
        self._storage_url = settings.storage_url
        self._key = settings.supabase_service_role_key
        self._headers = {"apikey": self._key, "Authorization": f"Bearer {self._key}"}
        self._client = client

    async def list_users(self, page: int, per_page: int) -> list[dict]:
        """`GET /admin/users?page=&per_page=` 한 쪽(1부터). 빈 목록이면 끝이다."""
        response = await self._client.get(
            f"{self._auth_url}/admin/users", params={"page": page, "per_page": per_page}, headers=self._headers,
        )
        response.raise_for_status()
        return response.json().get("users") or []

    async def fetch_user(self, user_id: UUID | str) -> dict:
        """`GET /admin/users/{id}` — 그 auth 사용자 전체(identities · created_at). 실패하면 예외다."""
        response = await self._client.get(f"{self._auth_url}/admin/users/{user_id}", headers=self._headers)
        response.raise_for_status()
        return response.json()

    async def delete_user(self, profile_id: UUID | str) -> None:
        """auth 사용자째 지운다 — profiles 와 딸린 표는 FK cascade 다(pr3-db-report §2, 편차 2)."""
        response = await self._client.delete(f"{self._auth_url}/admin/users/{profile_id}", headers=self._headers)
        response.raise_for_status()

    async def logout_everywhere(self, authorization: str) -> None:
        """`POST /logout?scope=global` — 그 사용자의 모든 기기 세션을 끊는다. 사용자 본인의 토큰으로 부른다."""
        response = await self._client.post(
            f"{self._auth_url}/logout", params={"scope": "global"},
            headers={"apikey": self._key, "Authorization": authorization},
        )
        response.raise_for_status()

    async def empty_folder(self, bucket: str, profile_id: UUID | str) -> None:
        """`{profile_id}/` 아래 파일을 전부 지운다. 목록 · 삭제 어느 쪽이든 실패하면 예외다.

        경로는 네 버킷 모두 `{profile_id}/{uuid}.확장자` 한 층이라 한 번 목록으로 끝난다.
        ponytail: 한 사람 파일이 1000개를 넘으면 남는다(사진 4장 + 아바타 몇 장이 전부다) — 넘으면 offset 으로 돈다."""
        listed = await self._client.post(
            f"{self._storage_url}/object/list/{bucket}",
            json={"prefix": f"{profile_id}/", "limit": 1000, "offset": 0},
            headers=self._headers,
        )
        listed.raise_for_status()
        paths = [f"{profile_id}/{entry['name']}" for entry in listed.json()]
        if not paths:
            return  # prefixes 는 한 개 이상이어야 한다(Storage 스키마 minItems 1)
        deleted = await self._client.request(
            "DELETE", f"{self._storage_url}/object/{bucket}", json={"prefixes": paths}, headers=self._headers,
        )
        deleted.raise_for_status()
