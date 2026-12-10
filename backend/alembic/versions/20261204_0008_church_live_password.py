"""Start with no shared password. Keep legacy hashes for rollback only."""
from alembic import op
import sqlalchemy as sa

revision = "20261204_0008"
down_revision = "20261204_0007"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("churches", sa.Column("live_entry_password_hash", sa.String(255), nullable=True))


def downgrade() -> None:
    op.drop_column("churches", "live_entry_password_hash")
