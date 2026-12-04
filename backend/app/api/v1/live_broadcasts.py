from fastapi import APIRouter, HTTPException, status

from app.dependencies.auth import CurrentUser, DatabaseSession
from app.dependencies.permissions import LiveManagePermission
from app.schemas.live_broadcast import (
    LivePasswordStatus,
    LivePasswordUpdate,
    LiveEntryRequest,
    LiveEntryResponse,
    LiveBroadcastCreateRequest,
    LiveBroadcastResponse,
    LiveBroadcastUpdateRequest,
)
from app.services.live_broadcast_service import LiveBroadcastService
from app.services.live_entry_limit import LiveEntryLimit

router = APIRouter()
_entry_limit = LiveEntryLimit()


@router.get("/password", response_model=LivePasswordStatus)
def password_status(
    church_id: int, _permission: LiveManagePermission, session: DatabaseSession
) -> LivePasswordStatus:
    return LiveBroadcastService(session).password_status(church_id)


@router.patch("/password", response_model=LivePasswordStatus)
def set_password(
    church_id: int, request: LivePasswordUpdate,
    _permission: LiveManagePermission, session: DatabaseSession,
) -> LivePasswordStatus:
    return LiveBroadcastService(session).set_password(church_id, request.password)


@router.get("/current", response_model=LiveBroadcastResponse | None)
def get_current_live_broadcast(
    church_id: int,
    current_user: CurrentUser,
    session: DatabaseSession,
) -> LiveBroadcastResponse | None:
    return LiveBroadcastService(session).current(church_id, current_user.id)


@router.post("/{broadcast_id}/enter", response_model=LiveEntryResponse)
def enter_live_broadcast(
    church_id: int,
    broadcast_id: int,
    request: LiveEntryRequest,
    current_user: CurrentUser,
    session: DatabaseSession,
) -> LiveEntryResponse:
    if not _entry_limit.allow(current_user.id, church_id):
        raise HTTPException(status_code=429, detail="입장 요청이 많습니다. 1분 후 다시 시도해주세요.")
    url = LiveBroadcastService(session).enter(
        church_id, broadcast_id, current_user.id, request.password
    )
    return LiveEntryResponse(youtube_url=url)


@router.get("", response_model=list[LiveBroadcastResponse])
def list_live_broadcasts(
    church_id: int,
    _permission: LiveManagePermission,
    session: DatabaseSession,
) -> list[LiveBroadcastResponse]:
    return LiveBroadcastService(session).list_broadcasts(church_id)


@router.post("", response_model=LiveBroadcastResponse, status_code=status.HTTP_201_CREATED)
def create_live_broadcast(
    church_id: int,
    request: LiveBroadcastCreateRequest,
    _permission: LiveManagePermission,
    session: DatabaseSession,
) -> LiveBroadcastResponse:
    return LiveBroadcastService(session).create(church_id, request)


@router.patch("/{broadcast_id}", response_model=LiveBroadcastResponse)
def update_live_broadcast(
    church_id: int,
    broadcast_id: int,
    request: LiveBroadcastUpdateRequest,
    _permission: LiveManagePermission,
    session: DatabaseSession,
) -> LiveBroadcastResponse:
    return LiveBroadcastService(session).update(church_id, broadcast_id, request)
