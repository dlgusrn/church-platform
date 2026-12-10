from fastapi import APIRouter, Query, Response, status

from app.dependencies.auth import CurrentUser, DatabaseSession
from app.dependencies.permissions import (
    ApprovedChurchMembership,
    NoticeCreatePermission,
    NoticeDeletePermission,
    NoticeUpdatePermission,
    NoticeViewPermission,
)
from app.schemas.notice import NoticeCreateRequest, NoticeResponse, NoticeUpdateRequest
from app.services.notice_service import NoticeService

router = APIRouter()


@router.get("", response_model=list[NoticeResponse])
def list_notices(
    church_id: int,
    _membership: ApprovedChurchMembership,
    _permission: NoticeViewPermission,
    current_user: CurrentUser,
    session: DatabaseSession,
    include_owned: bool = False,
    offset: int = Query(default=0, ge=0),
    limit: int | None = Query(default=None, ge=1, le=200),
) -> list[NoticeResponse]:
    return NoticeService(session, current_user.id).list_notices(church_id, include_owned=include_owned, offset=offset, limit=limit)


@router.get("/{notice_id}", response_model=NoticeResponse)
def get_notice(
    church_id: int,
    notice_id: int,
    _membership: ApprovedChurchMembership,
    _permission: NoticeViewPermission,
    current_user: CurrentUser,
    session: DatabaseSession,
) -> NoticeResponse:
    return NoticeService(session, current_user.id).get_notice(church_id, notice_id)


@router.post("", response_model=NoticeResponse, status_code=status.HTTP_201_CREATED)
def create_notice(
    church_id: int,
    request: NoticeCreateRequest,
    _membership: ApprovedChurchMembership,
    _permission: NoticeCreatePermission,
    current_user: CurrentUser,
    session: DatabaseSession,
) -> NoticeResponse:
    return NoticeService(session, current_user.id).create(church_id, current_user.id, request)


@router.patch("/{notice_id}", response_model=NoticeResponse)
def update_notice(
    church_id: int,
    notice_id: int,
    request: NoticeUpdateRequest,
    _membership: ApprovedChurchMembership,
    _permission: NoticeUpdatePermission,
    current_user: CurrentUser,
    session: DatabaseSession,
) -> NoticeResponse:
    return NoticeService(session, current_user.id).update(church_id, notice_id, request)


@router.delete("/{notice_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_notice(
    church_id: int,
    notice_id: int,
    _membership: ApprovedChurchMembership,
    _permission: NoticeDeletePermission,
    current_user: CurrentUser,
    session: DatabaseSession,
) -> Response:
    NoticeService(session, current_user.id).delete(church_id, notice_id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.get("/{notice_id}/image")
def notice_image(church_id: int, notice_id: int, _membership: ApprovedChurchMembership,
                 _permission: NoticeViewPermission, current_user: CurrentUser,
                 session: DatabaseSession) -> Response:
    from app.core.exceptions import NotFoundError

    service = NoticeService(session, current_user.id)
    service.get_notice(church_id, notice_id)
    item = service.notices.visible(notice_id, church_id)
    if item is None or not item.image_type or not item.image_data:
        raise NotFoundError("Notice image not found")
    return Response(item.image_data, media_type=item.image_type,
                    headers={"Cache-Control": "private, no-store", "X-Content-Type-Options": "nosniff"})
