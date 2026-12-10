"""Live viewer presence and church administration history."""
from alembic import op
import sqlalchemy as sa

revision = "20261207_0020"
down_revision = "20261205_0019"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table("live_presence",
        sa.Column("broadcast_id", sa.BigInteger(), sa.ForeignKey("live_broadcasts.id", name="fk_live_presence_broadcast_id", ondelete="CASCADE"), nullable=False),
        sa.Column("user_id", sa.BigInteger(), sa.ForeignKey("users.id", name="fk_live_presence_user_id", ondelete="CASCADE"), nullable=False),
        sa.Column("entered_at", sa.DateTime(), nullable=False),
        sa.Column("seen_at", sa.DateTime(), nullable=False),
        sa.PrimaryKeyConstraint("broadcast_id", "user_id", name="pk_live_presence"))
    op.create_table("admin_events",
        sa.Column("id", sa.BigInteger(), nullable=False),
        sa.Column("church_id", sa.BigInteger(), nullable=False),
        sa.Column("actor_id", sa.BigInteger(), nullable=False),
        sa.Column("resource", sa.String(50), nullable=False),
        sa.Column("target_id", sa.BigInteger(), nullable=False),
        sa.Column("action", sa.String(50), nullable=False),
        sa.Column("created_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.PrimaryKeyConstraint("id", name="pk_admin_events"))
    op.create_index("ix_admin_events_church_id", "admin_events", ["church_id"])


def downgrade():
    op.drop_table("admin_events")
    op.drop_table("live_presence")
