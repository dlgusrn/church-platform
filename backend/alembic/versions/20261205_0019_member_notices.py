"""Allow the default member role to read notices without resetting overrides."""
from alembic import op

revision = "20261205_0019"
down_revision = "20261205_0018"
branch_labels = None
depends_on = None


def upgrade():
    op.execute("""
        INSERT INTO role_permissions (role_id, permission_id)
        SELECT r.id, p.id FROM roles r
        JOIN permissions p ON p.code = 'notice.view'
        LEFT JOIN role_permissions rp ON rp.role_id = r.id AND rp.permission_id = p.id
        WHERE r.church_id IS NULL AND r.is_system = 1 AND r.code = 'member'
          AND rp.role_id IS NULL
    """)


def downgrade():
    # Keep grants that may have existed before the migration.
    pass
