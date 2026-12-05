from datetime import date

from sqlalchemy import JSON, BigInteger, ForeignKey, Index, String, Text, UniqueConstraint, LargeBinary
from sqlalchemy.dialects.mysql import MEDIUMBLOB
from sqlalchemy.orm import Mapped, mapped_column, relationship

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

    attachments: Mapped[list["Receipt"]] = relationship(lazy="selectin", order_by="Receipt.id")

    @property
    def receipts(self) -> list[int]:
        return [r.id for r in self.attachments if r.active]

    @property
    def total(self) -> int:
        return sum(item["amount"] for item in self.items)


class ExpenseCategory(Base):
    __tablename__ = "expense_categories"
    __table_args__ = (UniqueConstraint("church_id", "name", name="uq_expense_category_name"),)

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    church_id: Mapped[int] = mapped_column(BigInteger, ForeignKey("churches.id"))
    name: Mapped[str] = mapped_column(String(60))
    active: Mapped[bool] = mapped_column(default=True)


class Receipt(Base):
    __tablename__ = "expense_receipts"

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    expense_id: Mapped[int] = mapped_column(BigInteger, ForeignKey("expenses.id", ondelete="CASCADE"), index=True)
    active: Mapped[bool] = mapped_column(default=True)
    image: Mapped[bytes] = mapped_column(LargeBinary().with_variant(MEDIUMBLOB(), "mysql"), deferred=True)
