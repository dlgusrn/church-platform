"""Invalidate previous logins after a password change."""
from alembic import op
import sqlalchemy as sa

revision = "20261205_0010"
down_revision = "20261205_0009"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("users", sa.Column("auth_version", sa.Integer(), nullable=False, server_default="0"))


def downgrade():
    op.drop_column("users", "auth_version")
