from typing import TYPE_CHECKING

from sqlalchemy import BigInteger, Boolean, String, true
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.models.base import Base, TimestampMixin

if TYPE_CHECKING:
    from app.models.live_broadcast import LiveBroadcast
    from app.models.membership import ChurchMembership
    from app.models.notice import Notice
    from app.models.popup_notice import PopupNotice
    from app.models.role import Role
    from app.models.worship_schedule import WorshipSchedule
    from app.models.video import Video, VideoCategory, VideoCollection


class Church(TimestampMixin, Base):
    __tablename__ = "churches"

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    name: Mapped[str] = mapped_column(String(150), nullable=False)
    code: Mapped[str] = mapped_column(String(80), nullable=False, unique=True, index=True)
    is_active: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True, server_default=true())

    pastor: Mapped[str | None] = mapped_column(String(100))
    phone: Mapped[str | None] = mapped_column(String(32))
    address: Mapped[str | None] = mapped_column(String(255))
    introduction: Mapped[str | None] = mapped_column(String(2000))

    live_entry_password_hash: Mapped[str | None] = mapped_column(String(255))

    memberships: Mapped[list["ChurchMembership"]] = relationship(back_populates="church")
    roles: Mapped[list["Role"]] = relationship(back_populates="church")
    worship_schedules: Mapped[list["WorshipSchedule"]] = relationship(
        back_populates="church", cascade="all, delete-orphan"
    )
    live_broadcasts: Mapped[list["LiveBroadcast"]] = relationship(
        back_populates="church", cascade="all, delete-orphan"
    )
    notices: Mapped[list["Notice"]] = relationship(
        back_populates="church", cascade="all, delete-orphan"
    )
    popup_notices: Mapped[list["PopupNotice"]] = relationship(
        back_populates="church", cascade="all, delete-orphan"
    )
    videos: Mapped[list["Video"]] = relationship(back_populates="church", cascade="all, delete-orphan")
    video_categories: Mapped[list["VideoCategory"]] = relationship(back_populates="church", cascade="all, delete-orphan")
    video_collections: Mapped[list["VideoCollection"]] = relationship(back_populates="church", cascade="all, delete-orphan")
