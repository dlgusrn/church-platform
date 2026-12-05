"""Church audio library and management permission."""
import sqlalchemy as sa
from alembic import op

revision = "20261205_0016"
down_revision = "20261205_0015"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "audio_items",
        sa.Column("id", sa.BigInteger(), nullable=False),
        sa.Column("church_id", sa.BigInteger(), nullable=False),
        sa.Column("title", sa.String(150), nullable=False),
        sa.Column("speaker", sa.String(100), nullable=False),
        sa.Column("url", sa.String(2048), nullable=False),
        sa.Column("published", sa.Boolean(), nullable=False),
        sa.Column("created_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.PrimaryKeyConstraint("id", name="pk_audio_items"),
        sa.ForeignKeyConstraint(["church_id"], ["churches.id"],
                                name="fk_audio_items_church_id", ondelete="CASCADE"),
    )
    op.create_index("ix_audio_items_church_id", "audio_items", ["church_id"])
    op.execute("""INSERT INTO permissions (code, name)
        SELECT 'media.audio.manage', 'media.audio.manage'
        WHERE NOT EXISTS (SELECT 1 FROM permissions WHERE code='media.audio.manage')""")
    op.execute("""INSERT INTO role_permissions (role_id, permission_id)
        SELECT r.id, p.id FROM roles r CROSS JOIN permissions p
        WHERE r.code='admin' AND r.church_id IS NULL AND r.is_system=1
        AND p.code='media.audio.manage' AND NOT EXISTS (
            SELECT 1 FROM role_permissions rp WHERE rp.role_id=r.id AND rp.permission_id=p.id
        )""")


def downgrade():
    op.execute("DELETE FROM permissions WHERE code='media.audio.manage'")
    op.drop_table("audio_items")
