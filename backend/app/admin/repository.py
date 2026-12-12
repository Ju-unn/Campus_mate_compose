"""관리자 명단(admin_users)과 작업 기록(admin_actions). 둘 다 RLS 정책 0개 · service_role 전용 표다(설계 10-18 §7).
인증샷 검수(§8-1)도 여기서 읽고 DB 함수 admin_review_heart_task 로 바꾼다. 신고 검수(§8-2)도 여기서 읽는다."""
import asyncio
from datetime import datetime
from uuid import UUID

from fastapi import HTTPException

from app.admin.paging import Page
from app.core import errors
from app.core.http import error_code, raise_for_status
from app.core.postgrest import PostgrestRepository

# 관리자 웹이 읽는 기계용 이유 코드. not_admin 은 관문(caller.py)과 DB 함수의 명단 확인(admin_assert)이 같이 쓴다.
NOT_ADMIN = "not_admin"
NOT_FOUND = "not_found"
ALREADY_REVIEWED = "already_reviewed"
# 신고 닫기 · 정지 · 해제 · 가림 해제 · 글 가림에서 "이미 그 상태" (두 관리자가 같은 건을 누른 두 번째).
ALREADY_DONE = "already_done"
# 하트 조정 · 탈퇴 대행 · 열람의 막힘. DB 함수가 CM409 의 message 로 이유를 알려 준다(20261018120000).
INSUFFICIENT_HEARTS = "insufficient_hearts"
ACCOUNT_WITHDRAWN = "account_withdrawn"
# 같은 대상 함께 닫기 · 가림 해제는 운영자가 본 신고 id 목록(seen_report_ids)이 있어야 한다 — 없으면 상세를 연 뒤 들어온 새 신고까지 닫는다.
SEEN_REPORTS_REQUIRED = "seen_reports_required"
# 검수 화면 한 줄에 필요한 칸. storage_paths(사진 1~3장)는 서명 URL 을 만드는 데만 쓰고 응답에는 싣지 않는다.
_SUBMISSION_SELECT = ("id,task,status,reject_reason,reward_hearts,created_at,reviewed_at,storage_paths,"
                      "profiles(id,nickname,universities(name))")
REPORTER_SELECT = "reporter:profiles!reporter_id(id,nickname,status,auto_hidden_at,universities(name))"
# 신고 목록 한 줄. reports 는 profiles 를 두 번 가리켜서(reporter_id · target_profile_id) 두 쪽 모두 FK 칸 이름으로 짚는다.
# 신고한 사람은 대상과 같은 칸만 고른다(메일 · 전화 · 실명 없음 — 관리자 웹 신고자 표시 12-12). 사본(target_snapshot)은 한 건을 고를 때만 읽는다 — 목록 줄의 투표 질문 · 댓글 본문 앞부분만 별칭(preview_question · preview_body)으로 고른다.
_REPORT_SELECT = ("id,target_type,target_id,reason,reason_note,status,created_at,resolved_at,"
                  "preview_question:target_snapshot->>question,preview_body:target_snapshot->>body,"
                  "target_profile:profiles!target_profile_id(id,nickname,status,auto_hidden_at,universities(name)),"
                  f"{REPORTER_SELECT}")
# 신고 대상 종류(report_target) → 글 표. 모두 status 가 content_status(visible · blinded)다.
CONTENT_TABLES = {"poll": "polls", "friend_review": "friend_reviews", "poll_comment": "poll_comments"}
_MESSAGE_SELECT = "id,sender_id,kind,body,created_at"


def _ids(ids: list[UUID] | None) -> list[str] | None:
    return None if ids is None else [str(i) for i in ids]


class AdminRepository(PostgrestRepository):

    async def is_admin(self, user_id: UUID) -> bool:
        response = await self._get("admin_users", params={"user_id": f"eq.{user_id}", "select": "user_id"})
        # 명단을 못 읽으면 500 이다 — "관리자 아님" 으로도 "관리자" 로도 넘기지 않는다.
        response.raise_for_status()
        return bool(response.json())

    async def record_action(
        self, admin_user_id: UUID, action: str, *,
        target_type: str | None = None, target_id: str | None = None,
        before: dict | None = None, after: dict | None = None,
        reason: str | None = None, ip: str | None = None,
    ) -> None:
        """작업 기록 한 줄. 관리자 쓰기 경로는 모두 같은 요청 안에서 이걸 부르고, 실패는 삼키지 않는다 —
        기록 없는 조치를 남기지 않으려면 요청도 실패해야 한다(설계 §8 머리).
        before · after 에 전화번호 · 카카오톡 아이디 원문을 넣지 않는다(열람은 "열람했다" 만 남긴다).
        표의 check(동작 이름 형식 · 사유 길이) 위반은 422, 그 밖의 실패는 500 이다(core/http.raise_for_status)."""
        response = await self._post("admin_actions", json={
            "admin_user_id": str(admin_user_id), "action": action,
            "target_type": target_type, "target_id": target_id,
            "before": before, "after": after, "reason": reason, "ip": ip,
        })
        raise_for_status(response)

    async def list_heart_submissions(self, status: str, task: str | None, page: Page) -> tuple[list[dict], int]:
        """오래된 순(먼저 낸 사람부터 본다) 한 쪽과 전체 건수."""
        params = {"select": _SUBMISSION_SELECT, "status": f"eq.{status}", "order": "created_at.asc,id.asc"}
        if task:
            params["task"] = f"eq.{task}"
        return await self.read_page("heart_task_submissions", params, page)

    async def fetch_heart_submission(self, submission_id: UUID) -> dict | None:
        response = await self._get("heart_task_submissions", params={
            "select": _SUBMISSION_SELECT, "id": f"eq.{submission_id}",
        })
        raise_for_status(response)
        rows = response.json()
        return rows[0] if rows else None

    async def fetch_previous_heart_submissions(
        self, profile_id: str, task: str, exclude_id: str, limit: int = 5,
    ) -> list[dict]:
        """같은 사람 · 같은 항목의 다른 제출 중 사진이 남은 것(60일 정리로 비운 `{}` 는 뺀다), 최근 순 — "이미 쓴 캡처예요" 판단용."""
        response = await self._get("heart_task_submissions", params={
            "select": "id,status,created_at,storage_paths",
            "profile_id": f"eq.{profile_id}", "task": f"eq.{task}", "id": f"neq.{exclude_id}",
            "storage_paths": "not.eq.{}", "order": "created_at.desc", "limit": str(limit),
        })
        raise_for_status(response)
        return response.json()

    async def _rows(self, path: str, params: dict) -> list[dict]:
        response = await self._get(path, params=params)
        raise_for_status(response)
        return response.json()

    async def _count(self, path: str, params: dict) -> int:
        """전체 건수 — Content-Range 의 `/` 뒤(`AccountRepository.count_contact_blocks_not_on` 와 같은 방식)."""
        response = await self._client.get(
            f"{self._postgrest_url}/{path}", params={**params, "limit": "1"}, headers=self._with_prefer("count=exact"),
        )
        raise_for_status(response)
        return int(response.headers["content-range"].rsplit("/", 1)[1])

    async def read_page(self, path: str, params: dict, page: Page) -> tuple[list[dict], int]:
        """한 쪽(offset · limit)과 같은 조건의 전체 건수를 한 번에 — `Prefer: count=exact` 의 Content-Range `/` 뒤.
        params 의 order 끝에 id 를 붙여 둔다(동점이면 쪽 사이에 줄이 겹치거나 빠진다).
        offset 이 전체보다 크면 PostgREST 가 건수 없이 416 으로 답한다 — 빈 쪽으로 보고 건수만 다시 센다."""
        response = await self._client.get(
            f"{self._postgrest_url}/{path}", params={**params, "offset": str(page.offset), "limit": str(page.size)},
            headers=self._with_prefer("count=exact"),
        )
        if response.status_code == 416:
            return [], await self._count(path, params)
        raise_for_status(response)
        return response.json(), int(response.headers["content-range"].rsplit("/", 1)[1])

    async def list_reports(self, status: str, target_type: str | None, page: Page) -> tuple[list[dict], int]:
        """열린 신고는 오래된 순(애플 1.2 신속 조치 — 먼저 들어온 신고부터 본다), 닫힌 신고는 최근 순. 한 쪽과 전체 건수."""
        order = "created_at.asc,id.asc" if status == "open" else "created_at.desc,id.desc"
        params = {"select": _REPORT_SELECT, "status": f"eq.{status}", "order": order}
        if target_type:
            params["target_type"] = f"eq.{target_type}"
        return await self.read_page("reports", params, page)

    async def count_open_reporters_by_target(self, profile_ids: list[str]) -> dict[str, int]:
        """목록 줄마다 그 사람의 열린 신고의 서로 다른 신고자 수 — 한 번에 묶어 센다. 자동 가림이 세는 기준
        (safety/repository.py count_open_reporters)과 같아 탈퇴해 비게 된 신고자(reporter_id null)는 세지 않는다.
        shortcut: PostgREST 응답 상한(기본 1000줄)을 넘으면 세던 값이 잘린다 — 목록 한 쪽(최대 100줄)에 열린 신고가 1000건 넘을 일이 없다, 넘으면 count 함수로."""
        if not profile_ids:
            return {}
        rows = await self._rows("reports", {
            "select": "target_profile_id,reporter_id", "status": "eq.open", "target_profile_id": f"in.({','.join(profile_ids)})",
        })
        reporters: dict[str, set[str]] = {}
        for row in rows:
            if row["reporter_id"]:
                reporters.setdefault(row["target_profile_id"], set()).add(row["reporter_id"])
        return {target: len(ids) for target, ids in reporters.items()}

    async def fetch_report(self, report_id: UUID) -> dict | None:
        rows = await self._rows("reports", {"select": f"{_REPORT_SELECT},target_snapshot", "id": f"eq.{report_id}"})
        return rows[0] if rows else None

    async def fetch_other_reports(self, target_profile_id: str, exclude_id: str, limit: int = 20) -> list[dict]:
        """같은 사람을 향한 다른 신고, 최근 순. 줄마다 그 줄의 신고자(목록과 같은 칸)."""
        return await self._rows("reports", {
            "select": f"id,target_type,reason,status,created_at,{REPORTER_SELECT}",
            "target_profile_id": f"eq.{target_profile_id}", "id": f"neq.{exclude_id}",
            "order": "created_at.desc", "limit": str(limit),
        })

    async def fetch_content_status(self, target_type: str, content_id: str) -> str | None:
        """투표 글 · 지인 리뷰 · 댓글의 지금 상태. 글이 아닌 신고이거나 글이 지워졌으면 None."""
        table = CONTENT_TABLES.get(target_type)
        if table is None:
            return None
        rows = await self._rows(table, {"id": f"eq.{content_id}", "select": "status"})
        return rows[0]["status"] if rows else None

    async def fetch_chat_context(self, match_id: str, message_id: str, created_at: str, each_side: int) -> list[dict]:
        """신고된 줄과 그 앞뒤 each_side 줄, 오래된 순. 세 조회 모두 messages_match_created_index(match_id, created_at) 를 탄다.
        shortcut: 신고된 줄과 created_at 이 똑같은 다른 줄은 앞뒤 어디에도 안 잡힌다 — 마이크로초까지 같을 일이 드물어 그대로 둔다."""
        room = {"match_id": f"eq.{match_id}", "select": _MESSAGE_SELECT}
        before, line, after = await asyncio.gather(
            self._rows("messages", {**room, "created_at": f"lt.{created_at}", "order": "created_at.desc", "limit": str(each_side)}),
            self._rows("messages", {**room, "id": f"eq.{message_id}"}),
            self._rows("messages", {**room, "created_at": f"gt.{created_at}", "order": "created_at.asc", "limit": str(each_side)}),
        )
        return [*reversed(before), *line, *after]

    async def review_heart_task(
        self, admin_user_id: UUID, submission_id: UUID, status: str, reject_reason: str | None, ip: str | None,
    ) -> dict:
        """승인 · 반려와 작업 기록을 DB 함수 하나(한 트랜잭션)로. 하트 지급은 기존 트리거가 같은 트랜잭션에서 한다."""
        return await self._rpc("admin_review_heart_task", {
            "p_admin": str(admin_user_id), "p_submission": str(submission_id), "p_status": status,
            "p_reject_reason": reject_reason, "p_ip": ip,
        }, already=ALREADY_REVIEWED)

    async def resolve_report(
        self, admin_user_id: UUID, report_id: UUID, outcome: str, note: str | None, same_target: bool, ip: str | None,
        seen_report_ids: list[UUID] | None = None,
    ) -> dict:
        """조치 완료 / 기각과 작업 기록(닫힌 신고마다 한 줄)을 DB 함수 하나로. same_target 이면 같은 사람의 열린 신고 중
        seen_report_ids(운영자가 본 것)에 든 것만 함께 닫는다."""
        return await self._rpc("admin_resolve_report", {
            "p_admin": str(admin_user_id), "p_report": str(report_id), "p_outcome": outcome, "p_note": note,
            "p_same_target": same_target, "p_ip": ip, "p_seen": _ids(seen_report_ids),
        })

    async def act_on_profile(
        self, action: str, admin_user_id: UUID, profile_id: UUID, reason: str, ip: str | None,
        seen_report_ids: list[UUID] | None = None,
    ) -> dict:
        """action = suspend · unsuspend · unhide → DB 함수 admin_{action}_profile. 가림 해제는 그 사람의 열린 신고 중
        seen_report_ids(운영자가 본 것)에 든 것의 기각까지 함께 한다 — 그 목록은 가림 해제 함수만 받는다."""
        body = {"p_admin": str(admin_user_id), "p_profile": str(profile_id), "p_reason": reason, "p_ip": ip}
        if action == "unhide":
            body["p_seen"] = _ids(seen_report_ids)
        return await self._rpc(f"admin_{action}_profile", body)

    async def set_content_status(
        self, admin_user_id: UUID, target_type: str, content_id: UUID, status: str, reason: str, ip: str | None,
    ) -> dict:
        """투표 글 · 지인 리뷰 · 댓글 가림 / 해제와 작업 기록. target_type 은 report_target 값(poll · friend_review · poll_comment)이다."""
        return await self._rpc("admin_set_content_status", {
            "p_admin": str(admin_user_id), "p_target": target_type, "p_content": str(content_id), "p_status": status,
            "p_reason": reason, "p_ip": ip,
        })

    async def create_notice(self, admin_user_id: UUID, notice_id: UUID, title: str, body: str,
                            image_path: str | None, ip: str | None) -> dict:
        """공지 한 줄 + 작업 기록(notice_create)을 DB 함수 한 번에(할 일 21). 제목 · 본문 길이 위반(23514)은 422."""
        return await self._rpc("admin_create_notice", {
            "p_admin": str(admin_user_id), "p_id": str(notice_id), "p_title": title, "p_body": body,
            "p_image_path": image_path, "p_ip": ip,
        })

    async def delete_notice(self, admin_user_id: UUID, notice_id: UUID, reason: str, ip: str | None) -> dict:
        """공지 지우기 + 작업 기록(notice_delete). 지운 그림 경로(없으면 null)를 돌려준다 — 부른 쪽이 Storage 에서 지운다."""
        return await self._rpc("admin_delete_notice", {
            "p_admin": str(admin_user_id), "p_id": str(notice_id), "p_reason": reason, "p_ip": ip,
        })

    async def list_notices(self, *, before: datetime | None, before_id: UUID | None, limit: int) -> list[dict]:
        """공지(가린 것 포함) 최신순 한 쪽. 작성자 칸은 없다(공지는 작성자가 없다). 커서는 채팅 메시지와 같은 (시각, id)."""
        params = {"kind": "eq.notice", "select": "id,title,question,image_path,status,created_at",
                  "order": "created_at.desc,id.desc", "limit": str(limit)}
        if before is not None:
            cursor = before.isoformat()
            params["or"] = f"(created_at.lt.{cursor},and(created_at.eq.{cursor},id.lt.{before_id}))"
        response = await self._get("polls", params)
        raise_for_status(response)
        return response.json()

    async def _rpc(self, name: str, body: dict, already: str = ALREADY_DONE, conflicts: dict[str, str] | None = None) -> dict:
        """조치 DB 함수들의 오류 약속(42501 · CM404 · CM409 · 22023)을 HTTP 로 바꾼다. 그 밖의 check 위반(기록 사유 500자 등)은 422.
        CM409 는 conflicts 에 DB 오류 message 가 있으면 그 이유 코드로, 아니면 already 로 보낸다."""
        response = await self._post(f"rpc/{name}", json=body)
        match error_code(response):
            # admin_assert 가 낸 것만(p_admin 이 명단에 없다 — 관문을 지난 뒤 명단에서 빠졌다). 다른 42501(권한 설정 실수)은 500 이다.
            # 코드가 읽혔으면 본문은 dict 다(error_code).
            case "42501" if response.json().get("message") == "not admin":
                raise HTTPException(status_code=403, detail=NOT_ADMIN)
            case "CM404":
                raise HTTPException(status_code=404, detail=NOT_FOUND)
            case "CM409":
                raise HTTPException(status_code=409, detail=(conflicts or {}).get(response.json().get("message"), already))
            case "22023":
                raise HTTPException(status_code=422, detail=errors.INVALID_INPUT)
        raise_for_status(response)
        return response.json()

    async def list_actions(
        self, *, admin: str | None, target: str | None, target_type: str | None, page: Page,
    ) -> tuple[list[dict], int]:
        """작업 기록, 최근 순(created_at, id) 한 쪽과 전체 건수 — 같은 트랜잭션 줄은 created_at 이 같아 id 로도 정렬한다."""
        params = {
            "select": "id,created_at,admin_user_id,action,target_type,target_id,before,after,reason,ip",
            "order": "created_at.desc,id.desc",
        }
        if admin:
            params["admin_user_id"] = f"eq.{admin}"
        if target:
            params["target_id"] = f"eq.{target}"
        if target_type:
            params["target_type"] = f"eq.{target_type}"
        return await self.read_page("admin_actions", params, page)

    async def profile_nicknames(self, profile_ids: list[str]) -> dict[str, str | None]:
        """프로필 id → 닉네임(한 번에 묶어 조회). 없는(지워진) 사람은 빠진다."""
        if not profile_ids:
            return {}
        rows = await self._rows("profiles", {"select": "id,nickname", "id": f"in.({','.join(profile_ids)})"})
        return {row["id"]: row["nickname"] for row in rows}
