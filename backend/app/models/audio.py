from sqlalchemy import BigInteger, ForeignKey, String
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base, TimestampMixin


class Audio(TimestampMixin, Base):
    __tablename__ = "audio_items"

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    church_id: Mapped[int] = mapped_column(
        BigInteger, ForeignKey("churches.id", ondelete="CASCADE"), index=True
    )
    title: Mapped[str] = mapped_column(String(150))
    speaker: Mapped[str] = mapped_column(String(100))
    url: Mapped[str] = mapped_column(String(2048))
    published: Mapped[bool]
