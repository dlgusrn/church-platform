import hashlib
from typing import Literal

from fastapi import APIRouter
from pydantic import BaseModel, Field, model_validator
from sqlalchemy import delete, or_, select

from app.core.exceptions import NotFoundError
from app.dependencies.auth import CurrentUser, DatabaseSession
from app.models.notice import Notice
from app.models.notification import Notification, PushDevice
from app.services.notifications import list_inbox, now, recipients
from app.services.push import configured

router = APIRouter()


class Installation(BaseModel):
    installation: str = Field(pattern=r"^[a-f0-9]{32}$", repr=False)

    @property
    def device_key(self):
        # A random per-installation value allows cleanup after an offline account switch.
        return hashlib.sha256(self.installation.encode()).hexdigest()


class Device(Installation):
    platform: Literal["ios", "android"]
    token: str = Field(min_length=16, max_length=2048, repr=False)

    @model_validator(mode="after")
    def validate_token(self):
        if self.platform == "ios" and any(c not in "0123456789abcdef" for c in self.token):
            raise ValueError("Invalid APNs device token")
        return self


@router.get("")
def inbox(current_user: CurrentUser, session: DatabaseSession):
    items = list_inbox(session, current_user.id)
    return dict(items=items, ios=configured("ios"), android=configured("android"))


@router.post("/{item_id}/read")
def mark_read(item_id: int, current_user: CurrentUser, session: DatabaseSession):
    item = session.get(Notification, item_id)
    if not item or item.user_id != current_user.id:
        raise NotFoundError("알림을 찾을 수 없습니다.")
    if not recipients(session, item.kind, item.source_id, current_user.id):
        raise NotFoundError("더 이상 볼 수 없는 알림입니다.")
    content = session.get(Notice, item.source_id).content if item.kind == "notice" else None
    item.read_at = item.read_at or now()
    session.commit()
    return {"read": True, "content": content}


@router.post("/devices")
def register(data: Device, current_user: CurrentUser, session: DatabaseSession):
    digest = hashlib.sha256(data.token.encode()).hexdigest()
    matches = session.scalars(select(PushDevice).where(or_(
        PushDevice.installation == data.device_key, PushDevice.digest == digest
    )).with_for_update())
    keep = None
    for device in matches:
        if (device.user_id == current_user.id and device.installation == data.device_key
                and device.auth_version == current_user.auth_version):
            keep = device
        else:
            session.delete(device)
    session.flush()
    device = keep or PushDevice(user_id=current_user.id, installation=data.device_key,
                                auth_version=current_user.auth_version)
    device.platform, device.token, device.digest = data.platform, data.token, digest
    session.add(device)
    session.commit()
    return {"registered": True}


@router.post("/devices/remove")
def unregister(data: Installation, current_user: CurrentUser, session: DatabaseSession):
    session.execute(delete(PushDevice).where(PushDevice.installation == data.device_key))
    session.commit()
    return {"registered": False}
