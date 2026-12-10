"""Keep original web notice identifiers and protected attachments."""
from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects.mysql import MEDIUMBLOB

revision = "20261208_0026"
down_revision = "20261208_0025"
branch_labels = depends_on = None


def upgrade():
    for name, kind in [
        ("web_id", sa.BigInteger()), ("image_name", sa.String(255)),
        ("image_type", sa.String(32)), ("image_data", sa.LargeBinary().with_variant(MEDIUMBLOB(), "mysql", "mariadb")),
    ]:
        op.add_column("notices", sa.Column(name, kind))
    op.create_index("uq_notice_web", "notices", ["church_id", "web_id"], unique=True)


def downgrade():
    op.drop_index("uq_notice_web", table_name="notices")
    for name in ("image_data", "image_type", "image_name", "web_id"):
        op.drop_column("notices", name)
