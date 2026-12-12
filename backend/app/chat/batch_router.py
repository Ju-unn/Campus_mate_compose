import logging
from datetime import datetime

import httpx
from fastapi import APIRouter, Depends, Header

from app.cards.push import FcmSender, notify, send_pending
from app.cards.repository import CardRepository
from app.chat import gate
from app.chat.realtime import Broadcaster
from app.chat.pair_game import run_pair_game_reminders
from app.chat.repository import ChatRepository
from app.core.batch_auth import verify_oidc_token
from app.core.deps import get_client, get_settings
from app.core.logs import show_info
from app.core.time import SEOUL
from app.graduate_verification.repository import GraduateRequestRepository
from app.graduate_verification.retention import purge_graduate_photos
from app.graduate_verification.storage import GraduateCertStorage
from app.notifications.repository import NotificationRepository
from app.notifications.retention import purge_expired
from app.settings import Settings
from app.student_verification.repository import StudentVerificationRepository
from app.student_verification.retention import purge_student_id_photos
from app.student_verification.storage import StudentIdStorage

logger = logging.getLogger(__name__)
# 매시 요약(INFO)이 Cloud Run 로그에 보이게 한다 — core/logs.py.
show_info(logger)

router = APIRouter()

# 마감 3시간 전 마지막 알림 문구(gate.last_call_at). kind 는 앱이 이미 아는 trust_reminder 를 같이 쓴다 —
# 앱 업데이트 없이 설정 스위치 · 누르면 방으로 가기가 그대로 된다.
LAST_CALL_TITLE = "곧 매칭 대화가 사라져요"
LAST_CALL_BODY = "{deadline}까지 카카오톡 아이디 공유를 정해 주세요"


def last_call_body(deadline: datetime, now: datetime) -> str:
    """마감 시각을 서울 시간 "오전/오후 H시 M분"(분이 0이면 "H시")으로 넣는다. 보내는 날과 날짜가 다르면 앞에 "내일 "."""
    deadline = deadline.astimezone(SEOUL)
    hour = deadline.hour % 12 or 12
    text = f"{'오전' if deadline.hour < 12 else '오후'} {hour}시" + (f" {deadline.minute}분" if deadline.minute else "")
    if deadline.date() != now.astimezone(SEOUL).date():
        text = f"내일 {text}"
    return LAST_CALL_BODY.format(deadline=text)


async def run_chat_gate(repo: ChatRepository, push_repo: CardRepository, sender: FcmSender,
                        now: datetime) -> dict:
    """매시 정각(Asia/Seoul)에 도는 게이트 배치. 세 가지만 한다.

    ① 양쪽 다 수락했는데 도장이 빠진 매칭에 trust_passed_at 기록(기한과 상관없이, 백로그 16)
    ② 리마인드 창(매칭 48시간 뒤 = 마감 24시간 전) · 마지막 알림 창(마감 3시간 전)에 걸렸고 아직 수락하지 않은 사람에게 trust_reminder 푸시
       — 마지막 알림 수는 로그에만 남긴다(응답 dict 는 그대로)
    ③ 마감(매칭 72시간 뒤, gate.GATE_DEADLINE)을 넘겼고 아직 통과하지 않은 매칭에 chat_closed_at 기록

    셋 다 **한쪽이라도 나간 매칭은 건너뛴다**(결정 7·11). 거절은 곧 나가기라서, 닫아 봐야
    남은 사람의 기록만 목록에서 감춰진다. **한쪽이라도 정지된 매칭도 통째로 건너뛴다**(조각 6) —
    정지 중에 시간이 흘러 방이 닫히면 풀어 줘도 대화가 돌아오지 않는다."""
    reminded = 0
    last_called = 0
    closed = 0
    passed = 0
    gone = 0
    matches = await repo.fetch_open_matches()
    for match in matches:
        participants = match["match_participants"]
        if any(gate.is_gone(p) for p in participants):
            gone += 1
            continue

        if gate.is_passed([p["trust_response"] for p in participants]):
            # 양쪽 다 수락했는데 도장이 없는 방은 닫지 않고 찍는다. /trust 가 도장 직전에
            # 끊겼을 때 남는 자국인데, 닫아 버리면 되살릴 길이 없다. 기한 분기보다 먼저 봐야
            # 기한 전 방도 다음 매시 배치에서 바로 열린다(백로그 16). 둘 다 수락했으니 리마인드도 없다.
            if await repo.pass_trust_gate(match["id"], now):
                passed += 1
            continue

        created_at = datetime.fromisoformat(match["created_at"])
        if gate.remaining(created_at, now).total_seconds() <= 0:
            # 닫는다 = chat_closed_at 한 칸을 찍는 것뿐이다. 메시지는 남는다(결정 3·4).
            if await repo.close_chat(match["id"], now):
                closed += 1
            continue

        for participant in participants:
            responded = participant["trust_response"] is not None
            if gate.needs_reminder(created_at, now, responded):
                title, body, last_call = "신뢰 확인이 기다리고 있어요", "카카오톡 아이디를 공유할지 정해 주세요", False
            elif gate.needs_last_call(created_at, now, responded):
                title, body, last_call = LAST_CALL_TITLE, last_call_body(gate.deadline_at(created_at), now), True
            else:
                continue
            try:
                sent = await notify(
                    push_repo, sender, participant["profile_id"], "trust_reminder", title, body,
                    {"route": "chat", "match_id": str(match["id"])}, now=now,
                )
            except Exception:
                # 알림 한 건 때문에 뒷사람 리마인드와 마감까지 멈추는 쪽이 훨씬 나쁘다.
                logger.exception("신뢰 확인 리마인드 실패 match=%s last_call=%s", match["id"], last_call)
                continue
            # 알림을 끈 사람은 0 이 돌아온다 — 보낸 사람만 센다.
            if last_call:
                last_called += 1 if sent else 0
            else:
                reminded += 1 if sent else 0

    # 우리 통할까? 24시간 알림도 이 매시 배치에 붙인다(새 스케줄러 없음). 실패해도 위 결과는 그대로다.
    try:
        await run_pair_game_reminders(repo, push_repo, sender, now)
    except Exception:
        logger.exception("우리 통할까? 알림 배치 실패")

    logger.info("매시 채팅 배치 열린 방=%s 건너뜀(나감·정지)=%s 도장=%s 닫음=%s 리마인드=%s 마지막알림=%s",
                len(matches), gone, passed, closed, reminded, last_called)
    return {"reminded": reminded, "closed": closed, "passed": passed}


@router.post("/batch/chat-gate")
async def run_chat_gate_batch(
    authorization: str | None = Header(default=None),
    settings: Settings = Depends(get_settings),
    client: httpx.AsyncClient = Depends(get_client),
) -> dict:
    """Cloud Scheduler 전용. 카드 배치와 같은 스케줄러 ID 토큰을 쓴다 — 둘 다 우리 스케줄러만 부른다."""
    await verify_oidc_token(
        authorization,
        audience=settings.batch_audience,
        service_account_email=settings.batch_service_account,
    )

    key = settings.supabase_service_role_key
    # 마감으로 닫히는 방을 두 사람의 목록에서 바로 빼려고 실시간 이벤트를 쏜다(close_chat).
    # Realtime 이 죽었으면 첫 실패 뒤 나머지 방은 건너뛴다 — 방마다 제한시간을 기다리지 않는다. 앱은 목록 새로고침이 메운다.
    repo = ChatRepository(settings.postgrest_url, key, client,
                          broadcaster=Broadcaster(settings.supabase_url, key, client, give_up_after_failure=True))
    # notify() 가 보는 알림 스위치·기기 토큰은 조각 4 저장소가 들고 있다(router.py 와 같은 이유).
    push_repo = CardRepository(settings.postgrest_url, key, client)
    sender = FcmSender(settings.google_cloud_project, client)
    now = datetime.now(SEOUL)
    result = await run_chat_gate(repo, push_repo, sender, now=now)
    # 밤에 보류한 알림을 아침에 묶어 보내는 일도 이 매시 배치에 붙인다(결정 4 — 새 스케줄러 없음).
    deferred_sent = await send_pending(push_repo, sender, now)
    # 90일 지난 알림함 줄도 같은 배치가 지운다(설계 §8-4). 실패해도 위 결과는 그대로 돌려준다.
    purged = await purge_expired(NotificationRepository(settings.postgrest_url, key, client), now)
    # 학생증 사진 정리(사용자 결정 2026-10-11): 사람이 재검토한 시도의 남은 사진 삭제 + 검토 대기 30일 만료. 실패해도 위 결과는 그대로.
    try:
        photos = await purge_student_id_photos(
            StudentVerificationRepository(settings.postgrest_url, key, client),
            StudentIdStorage(settings.storage_url, key, client), now)
    except Exception as exc:
        # purge 는 스스로 예외를 삼키지만 마지막 방어선이다 — 앞 작업(리마인드 · 마감)의 결과를 잃지 않는다.
        logger.warning("학생증 사진 정리 실패 %s", type(exc).__name__)
        photos = {"photos_deleted": 0, "pending_expired": 0}
    # 졸업생 인증 사진 정리(결정 D12): 14일 지난 대기 신청 만료 · 이미 인증된 사람의 대기 닫기 · 결정된 줄에 남은 사진 삭제. 실패해도 위 결과는 그대로.
    try:
        graduate = await purge_graduate_photos(
            GraduateRequestRepository(settings.postgrest_url, key, client),
            GraduateCertStorage(settings.storage_url, key, client), now)
    except Exception as exc:
        logger.warning("졸업생 인증 사진 정리 실패 %s", type(exc).__name__)
        graduate = {"photos_deleted": 0, "pending_expired": 0, "verified_cancelled": 0}
    return {**result, "deferred_sent": deferred_sent, "notifications_purged": purged, **photos,
            **{f"graduate_{name}": count for name, count in graduate.items()}}
