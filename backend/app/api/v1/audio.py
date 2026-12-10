from pathlib import PurePosixPath
from typing import Annotated

from fastapi import APIRouter, Depends, Response, Request, Header, Query, HTTPException
from pydantic import BaseModel, ConfigDict, Field, HttpUrl, field_validator
from sqlalchemy import select

from app.core.exceptions import NotFoundError, ForbiddenError, AuthenticationError, ConflictError
from app.core.security import create_audio_playback_token, decode_token
from app.models.user import User
from app.models.church import Church
from app.services import audio_nas as nas
from app.services.video_playback_service import (
    VideoPlaybackService, PlaybackStreamDescriptor, PlaybackRangeError, PlaybackUpstreamError,
)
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
        if not value:
            return value
        parsed = HttpUrl(value)
        if (parsed.scheme != "https" or parsed.username or parsed.password
                or not value.lower().startswith("https://") or "\\" in value
                or any(c.isspace() for c in value)):
            raise ValueError("Use an HTTPS audio link without credentials")
        return value


class AudioResponse(AudioInput):
    id: int
    nas: bool = False


def public_item(item):
    internal = item.url.startswith(nas.PREFIX)
    return AudioResponse(id=item.id, title=item.title, speaker=item.speaker,
                         published=item.published, nas=internal, url="" if internal else item.url)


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
    return [public_item(row) for row in session.scalars(query.order_by(Audio.id.desc()))]


@router.post("", status_code=201)
def create_audio(church_id: int, body: AudioInput, session: DatabaseSession,
                 _: Manage) -> AudioResponse:
    if not body.url:
        raise HTTPException(422, "Audio URL required")
    item = Audio(church_id=church_id, **body.model_dump())
    session.add(item)
    session.commit()
    return public_item(item)


@router.patch("/{item_id}")
def edit_audio(church_id: int, item_id: int, body: AudioInput,
               session: DatabaseSession, _: Manage) -> AudioResponse:
    item = find_audio(session, church_id, item_id)
    if not body.url and not item.url.startswith(nas.PREFIX):
        raise HTTPException(422, "Audio URL required")
    for key, value in body.model_dump().items():
        if key == "url" and not value:
            continue
        setattr(item, key, value)
    session.commit()
    return public_item(item)


@router.delete("/{item_id}", status_code=204)
def delete_audio(church_id: int, item_id: int, session: DatabaseSession, _: Manage):
    session.delete(find_audio(session, church_id, item_id))
    session.commit()
    return Response(status_code=204)


class Selection(BaseModel):
    offset: int = Field(default=0, ge=0)
    path: str = Field(max_length=2044)


@router.get("/nas")
def folders(current_user: CurrentUser, _: Manage, session: DatabaseSession, folder: str = "",
            offset: int = Query(0, ge=0)):
    if not current_user.is_platform_admin:
        raise ForbiddenError("Platform administrator required")
    session.close()
    return nas.browse(folder, offset)


@router.post("/nas", status_code=201)
def register(church_id: int, body: Selection, current_user: CurrentUser,
             session: DatabaseSession, _: Manage) -> AudioResponse:
    if not current_user.is_platform_admin:
        raise ForbiddenError("Platform administrator required")
    nas.absolute(body.path, file=True)
    folder = body.path.rpartition("/")[0]
    user_id = current_user.id
    session.close()
    page = nas.browse(folder, body.offset)
    if not any(not row["folder"] and row["path"] == body.path for row in page["items"]):
        raise NotFoundError("Audio file no longer listed")
    user = session.get(User, user_id)
    if not user or not user.is_active or not user.is_platform_admin:
        raise ForbiddenError("Platform administrator required")
    AuthorizationService(session).require_church_permission(
        user_id=user_id, church_id=church_id, permission_code="media.audio.manage"
    )
    ref = nas.PREFIX + body.path
    session.scalar(select(Church).filter_by(id=church_id).with_for_update())
    existing = session.scalar(select(Audio).filter_by(church_id=church_id, url=ref).with_for_update())
    if existing:
        raise ConflictError("이미 등록된 음성입니다.")
    item = Audio(church_id=church_id, title=PurePosixPath(body.path).stem[:150],
                 speaker="", published=False, url=ref)
    session.add(item)
    session.commit()
    return public_item(item)


def playable(session, user_id, church_id, item_id, manage):
    AuthorizationService(session).require_church_permission(
        user_id=user_id, church_id=church_id,
        permission_code="media.audio.manage" if manage else "media.audio.view",
    )
    item = find_audio(session, church_id, item_id)
    if not item.url.startswith(nas.PREFIX) or not (manage or item.published):
        raise NotFoundError("Audio not available")
    return nas.absolute(item.url[len(nas.PREFIX):], file=True)


@router.post("/{item_id}/playback-session")
def playback(church_id: int, item_id: int, current_user: CurrentUser,
             session: DatabaseSession, manage: bool = False):
    playable(session, current_user.id, church_id, item_id, manage)
    return {"token": create_audio_playback_token(
        current_user.id, current_user.auth_version, church_id, item_id, manage
    )}


def authorized_path(church_id: int, item_id: int, session: DatabaseSession,
                    token: str = Header("", alias="X-Playback-Token")) -> str:
    claims = decode_token(token, "audio_playback")
    scope = claims.get("audio_scope")
    if scope not in ([church_id, item_id, True], [church_id, item_id, False]):
        raise AuthenticationError("Invalid audio session")
    user = session.get(User, int(claims["sub"]))
    if not user or not user.is_active or user.auth_version != claims.get("auth_version"):
        raise AuthenticationError("Invalid audio session")
    path = playable(session, user.id, church_id, item_id, scope[2])
    session.close()
    return path


@router.api_route("/{item_id}/stream", methods=["GET", "HEAD"], include_in_schema=False)
async def stream(request: Request, path: Annotated[str, Depends(authorized_path)]):
    try:
        response = await VideoPlaybackService(None).stream_prepared(
            PlaybackStreamDescriptor("nas-audio", path),
            range_header=request.headers.get("range"), method=request.method,
        )
    except PlaybackRangeError as exc:
        raise HTTPException(416, "Invalid range", headers=getattr(exc, "headers", None)) from None
    except PlaybackUpstreamError as exc:
        raise HTTPException(exc.status_code, "Audio unavailable") from None
    response.headers["Content-Type"] = nas.MIME[PurePosixPath(path).suffix.lower()]
    response.headers["Cache-Control"] = "private, no-store"
    return response
