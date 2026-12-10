"""Account inbox and pending device deliveries."""
from alembic import op
import sqlalchemy as sa

revision = "20261205_0015"
down_revision = "20261205_0014"
branch_labels = None
depends_on = None


def ref(name, table, constraint, primary=False):
    return sa.Column(name, sa.BigInteger(), sa.ForeignKey(table + ".id", name=constraint, ondelete="CASCADE"),
                     nullable=False, primary_key=primary)


def upgrade():
    op.create_table("notifications", sa.Column("id", sa.BigInteger(), primary_key=True),
                    ref("user_id", "users", "fk_notifications_user_id"), sa.PrimaryKeyConstraint("id", name="pk_notifications"), sa.Column("kind", sa.String(16), nullable=False),
                    sa.Column("source_id", sa.BigInteger(), nullable=False),
                    sa.Column("created_at", sa.DateTime(), nullable=False), sa.Column("read_at", sa.DateTime()))
    op.create_index("ix_notifications_user_id", "notifications", ["user_id"])
    op.create_table("push_devices", sa.Column("id", sa.BigInteger(), primary_key=True),
                    ref("user_id", "users", "fk_push_devices_user_id"), sa.PrimaryKeyConstraint("id", name="pk_push_devices"), sa.Column("auth_version", sa.Integer(), nullable=False),
                    sa.Column("installation", sa.String(64), nullable=False),
                    sa.Column("platform", sa.String(16), nullable=False),
                    sa.Column("token", sa.String(2048), nullable=False),
                    sa.Column("digest", sa.String(64), nullable=False),
                    sa.UniqueConstraint("digest", name="uq_push_devices_digest"),
                    sa.UniqueConstraint("installation", name="uq_push_devices_installation"))
    op.create_index("ix_push_devices_user_id", "push_devices", ["user_id"])
    op.create_table("push_deliveries", ref("notification_id", "notifications", "fk_push_deliveries_notification_id", True),
                    ref("device_id", "push_devices", "fk_push_deliveries_device_id", True), sa.Column("attempts", sa.Integer(), nullable=False),
                    sa.Column("due", sa.DateTime(), nullable=False),
                    sa.PrimaryKeyConstraint("notification_id", "device_id", name="pk_push_deliveries"))
    op.create_index("ix_push_deliveries_due", "push_deliveries", ["due"])


def downgrade():
    for name in ("push_deliveries", "push_devices", "notifications"):
        op.drop_table(name)
