"""Keep notice ownership separate from its audience."""
from alembic import op
import sqlalchemy as sa

revision = "20261205_0009"
down_revision = "20261204_0008"
branch_labels = None
depends_on = None


def upgrade():
    for owner, pk, notice_fk, church_fk, index in (
        ("notices", "pk_notices_targets", "fk_notices_targets_notice_id",
         "fk_notices_targets_church_id", "ix_notices_targets_church_id"),
        ("popup_notices", "pk_popup_notices_targets", "fk_popup_notices_targets_notice_id",
         "fk_popup_notices_targets_church_id", "ix_popup_notices_targets_church_id"),
    ):
        op.add_column(owner, sa.Column("audience_scope", sa.String(12), nullable=False, server_default="local"))
        table = owner + "_targets"
        op.create_table(
            table,
            sa.Column("notice_id", sa.BigInteger(), nullable=False),
            sa.Column("church_id", sa.BigInteger(), nullable=False),
            sa.PrimaryKeyConstraint("notice_id", "church_id", name=pk),
            sa.ForeignKeyConstraint(["notice_id"], [owner + ".id"], name=notice_fk, ondelete="CASCADE"),
            sa.ForeignKeyConstraint(["church_id"], ["churches.id"], name=church_fk, ondelete="RESTRICT"),
        )
        op.create_index(index, table, ["church_id"])


def downgrade():
    for owner in ("popup_notices", "notices"):
        op.drop_table(owner + "_targets")
        op.drop_column(owner, "audience_scope")
