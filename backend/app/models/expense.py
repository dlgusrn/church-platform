from datetime import date

from sqlalchemy import JSON, BigInteger, ForeignKey, Index, String, Text
from sqlalchemy.orm import Mapped, mapped_column

from app.models.base import Base, TimestampMixin


class Expense(TimestampMixin, Base):
    __tablename__ = "expenses"
    __table_args__ = (
        Index("ix_expenses_author", "church_id", "author_id", "id"),
        Index("ix_expenses_status", "church_id", "status", "id"),
    )

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    church_id: Mapped[int] = mapped_column(BigInteger, ForeignKey("churches.id"))
    author_id: Mapped[int] = mapped_column(BigInteger, ForeignKey("users.id"))
    author_name: Mapped[str] = mapped_column(String(100))
    title: Mapped[str] = mapped_column(String(150))
    spent_on: Mapped[date]
    department: Mapped[str] = mapped_column(String(100))
    note: Mapped[str] = mapped_column(Text)
    items: Mapped[list[dict]] = mapped_column(JSON)
    status: Mapped[str] = mapped_column(String(16), default="draft")
    version: Mapped[int] = mapped_column(default=1)
    history: Mapped[list[dict]] = mapped_column(JSON, default=list)

    @property
    def total(self) -> int:
        return sum(item["amount"] for item in self.items)
