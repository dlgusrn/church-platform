from typing import Annotated

from fastapi import APIRouter, Depends, Response
from pydantic import BaseModel, ConfigDict, Field, HttpUrl, field_validator
from sqlalchemy import select

from app.core.exceptions import NotFoundError
from app.core.permission_codes import PermissionCode
from app.dependencies.auth import CurrentUser, DatabaseSession
from app.dependencies.permissions import require_church_permission
from app.models.audio import Audio
from app.services.authorization_service import AuthorizationService

router = APIRouter()
Manage = Annotated[None, Depends(require_church_permission(PermissionCode.MEDIA_AUDIO_MANAGE))]


class AudioInput(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")
    title: str = Field(min_length=1, max_length=150)
    speaker: str = Field(default="", max_length=100)
    url: str = Field(max_length=2048)
    published: bool = False

    @field_validator("url")
    @classmethod
    def audio_url(cls, value: str) -> str:
        parsed = HttpUrl(value)
        if (parsed.scheme != "https" or parsed.username or parsed.password
                or not value.lower().startswith("https://") or "\\" in value
                or any(c.isspace() for c in value)):
            raise ValueError("Use an HTTPS audio link without credentials")
        return value


class AudioResponse(AudioInput):
    id: int


def find_audio(session, church_id, item_id):
    item = session.scalar(select(Audio).filter_by(church_id=church_id, id=item_id))
    if item is None:
        raise NotFoundError("Audio not found")
    return item


@router.get("")
def list_audio(church_id: int, current_user: CurrentUser, session: DatabaseSession,
               manage: bool = False) -> list[AudioResponse]:
    permission = PermissionCode.MEDIA_AUDIO_MANAGE if manage else PermissionCode.MEDIA_AUDIO_VIEW
    AuthorizationService(session).require_church_permission(
        user_id=current_user.id, church_id=church_id, permission_code=permission.value
    )
    query = select(Audio).filter_by(church_id=church_id)
    if not manage:
        query = query.where(Audio.published.is_(True))
    return session.scalars(query.order_by(Audio.id.desc())).all()


@router.post("", status_code=201)
def create_audio(church_id: int, body: AudioInput, session: DatabaseSession,
                 _: Manage) -> AudioResponse:
    item = Audio(church_id=church_id, **body.model_dump())
    session.add(item)
    session.commit()
    return item


@router.patch("/{item_id}")
def edit_audio(church_id: int, item_id: int, body: AudioInput,
               session: DatabaseSession, _: Manage) -> AudioResponse:
    item = find_audio(session, church_id, item_id)
    for key, value in body.model_dump().items():
        setattr(item, key, value)
    session.commit()
    return item


@router.delete("/{item_id}", status_code=204)
def delete_audio(church_id: int, item_id: int, session: DatabaseSession, _: Manage):
    session.delete(find_audio(session, church_id, item_id))
    session.commit()
    return Response(status_code=204)
