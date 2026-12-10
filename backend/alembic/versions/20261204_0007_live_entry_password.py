"""Store an optional password hash per live broadcast."""
from alembic import op
import sqlalchemy as sa

revision = "20261204_0007"
down_revision = "20260904_0006"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("live_broadcasts", sa.Column("entry_password_hash", sa.String(255), nullable=True))


def downgrade() -> None:
    op.drop_column("live_broadcasts", "entry_password_hash")
