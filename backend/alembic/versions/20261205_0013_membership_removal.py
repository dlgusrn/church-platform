"""Distinguish removed affiliations from rejected applications."""
from alembic import op
import sqlalchemy as sa

revision = "20261205_0013"
down_revision = "20261205_0012"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("church_memberships", sa.Column("removed_at", sa.DateTime(timezone=True)))


def downgrade():
    op.drop_column("church_memberships", "removed_at")
