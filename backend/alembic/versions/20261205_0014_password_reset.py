"""Short-lived administrator-issued account recovery codes."""
from alembic import op
import sqlalchemy as sa

revision = "20261205_0014"
down_revision = "20261205_0013"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("users", sa.Column("reset_digest", sa.String(64)))
    op.add_column("users", sa.Column("reset_expires_at", sa.DateTime(timezone=True)))


def downgrade():
    op.drop_column("users", "reset_expires_at")
    op.drop_column("users", "reset_digest")
