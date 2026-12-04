"""Optional church directory fields."""
from alembic import op
import sqlalchemy as sa

revision = "20261205_0011"
down_revision = "20261205_0010"
branch_labels = None
depends_on = None

fields = {"pastor": 100, "phone": 32, "address": 255, "introduction": 2000}


def upgrade():
    for name, size in fields.items():
        op.add_column("churches", sa.Column(name, sa.String(size), nullable=True))


def downgrade():
    for name in reversed(fields):
        op.drop_column("churches", name)
