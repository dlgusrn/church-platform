from sqlalchemy import BigInteger, Column, ForeignKey, String, Table, and_, or_
from sqlalchemy.orm import Mapped, declared_attr, mapped_column, relationship

from app.models.base import Base
from app.models.church import Church


class AudienceMixin:
    # Existing rows retain their original church without a data backfill.
    audience_scope: Mapped[str] = mapped_column(String(12), server_default="local", default="local")

    @declared_attr
    def targets(cls) -> Mapped[list[Church]]:
        links = Table(
            cls.__tablename__ + "_targets", Base.metadata,
            Column("notice_id", BigInteger, ForeignKey(cls.__tablename__ + ".id", ondelete="CASCADE"), primary_key=True),
            Column("church_id", BigInteger, ForeignKey("churches.id", ondelete="RESTRICT"), primary_key=True, index=True),
        )
        return relationship(Church, secondary=links, lazy="selectin", order_by=Church.id)

    @property
    def audience(self):
        ids = [self.church_id] if self.audience_scope == "local" else [c.id for c in self.targets]
        return {"all_churches": self.audience_scope == "all", "church_ids": ids}

    @classmethod
    def visible_in(cls, church_ids):
        return or_(
            cls.audience_scope == "all",
            and_(cls.audience_scope == "local", cls.church_id.in_(church_ids)),
            and_(cls.audience_scope == "selected", cls.targets.any(Church.id.in_(church_ids))),
        )
