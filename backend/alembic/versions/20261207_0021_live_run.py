"""Distinguish consecutive sessions of the same broadcast."""
from alembic import op
import sqlalchemy as sa

revision = "20261207_0021"
down_revision = "20261207_0020"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("live_broadcasts", sa.Column(
        "run_number", sa.Integer(), nullable=False, server_default="0"
    ))


def downgrade():
    op.drop_column("live_broadcasts", "run_number")
