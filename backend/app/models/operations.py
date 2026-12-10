from datetime import datetime

from sqlalchemy import BigInteger, DateTime, ForeignKey, String, func, Index, Integer
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base


class LivePresence(Base):
    __tablename__ = "live_presence"

    broadcast_id: Mapped[int] = mapped_column(BigInteger, ForeignKey("live_broadcasts.id", ondelete="CASCADE"), primary_key=True)
    user_id: Mapped[int] = mapped_column(BigInteger, ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    entered_at: Mapped[datetime] = mapped_column(DateTime)
    seen_at: Mapped[datetime] = mapped_column(DateTime)


class AdminEvent(Base):
    __tablename__ = "admin_events"

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    church_id: Mapped[int] = mapped_column(BigInteger, index=True)
    actor_id: Mapped[int] = mapped_column(BigInteger)
    resource: Mapped[str] = mapped_column(String(50))
    target_id: Mapped[int] = mapped_column(BigInteger)
    action: Mapped[str] = mapped_column(String(50))
    created_at: Mapped[datetime] = mapped_column(DateTime, server_default=func.now())


class WebBroadcast(Base):
    __tablename__ = "web_broadcasts"
    church_id: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    code: Mapped[str] = mapped_column(String(16), unique=True)
    source: Mapped[str | None] = mapped_column(String(100))
    broadcast_id: Mapped[int | None] = mapped_column(BigInteger)
    previous_hash: Mapped[str | None] = mapped_column(String(255))
    checked_at: Mapped[datetime] = mapped_column(DateTime)


class AppVisit(Base):
    __tablename__ = "app_visits"
    id: Mapped[int] = mapped_column(BigInteger().with_variant(Integer, 'sqlite'), primary_key=True)
    church_id: Mapped[int] = mapped_column(BigInteger)
    broadcast_id: Mapped[int] = mapped_column(BigInteger)
    run_number: Mapped[int]
    user_id: Mapped[int] = mapped_column(BigInteger)
    name: Mapped[str] = mapped_column(String(160))
    entered_at: Mapped[datetime] = mapped_column(DateTime)
    seen_at: Mapped[datetime] = mapped_column(DateTime)
    pending: Mapped[bool] = mapped_column(default=True)


Index("ix_visit_latest", AppVisit.broadcast_id, AppVisit.run_number, AppVisit.user_id, AppVisit.id)
Index("ix_visit_export", AppVisit.church_id, AppVisit.pending, AppVisit.id)
