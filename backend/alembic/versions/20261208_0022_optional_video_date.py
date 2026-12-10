"""Allow recordings with an unknown date."""
from alembic import op
import sqlalchemy as sa

revision = "20261208_0022"
down_revision = "20261207_0021"
branch_labels = None
depends_on = None


def upgrade():
    op.alter_column("videos", "recorded_at", existing_type=sa.DateTime(), nullable=True)


def downgrade():
    if op.get_bind().scalar(sa.text("SELECT COUNT(*) FROM videos WHERE recorded_at IS NULL")):
        raise RuntimeError("Fill missing recording dates before downgrading.")
    op.alter_column("videos", "recorded_at", existing_type=sa.DateTime(), nullable=False)
