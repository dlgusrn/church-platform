"""Separate platform administrators from local church roles."""
from alembic import op
import sqlalchemy as sa

revision = "20261205_0012"
down_revision = "20261205_0011"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("users", sa.Column("is_platform_admin", sa.Boolean(), nullable=False, server_default=sa.false()))
    op.add_column("church_memberships", sa.Column("platform_only", sa.Boolean(), nullable=False, server_default=sa.false()))


def downgrade():
    op.drop_column("church_memberships", "platform_only")
    op.drop_column("users", "is_platform_admin")
