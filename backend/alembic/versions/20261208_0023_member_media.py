"""Grant NAS playback to the default member role, preserving individual overrides."""
from alembic import op

revision = "20261208_0023"
down_revision = "20261208_0022"
branch_labels = None
depends_on = None


def upgrade():
    # Keep previously blocked members from gaining video via the new alternative grant.
    op.execute("""
        INSERT INTO membership_permission_overrides (membership_id, permission_id, effect)
        SELECT m.id, video.id, 'deny'
        FROM church_memberships m
        JOIN roles r ON r.id = m.role_id
        JOIN membership_permission_overrides o ON o.membership_id = m.id AND o.effect = 'deny'
        JOIN permissions vod ON vod.id = o.permission_id AND vod.code = 'vod.view'
        JOIN permissions video ON video.code = 'media.video.view'
        LEFT JOIN membership_permission_overrides v
            ON v.membership_id = m.id AND v.permission_id = video.id
        LEFT JOIN role_permissions rp ON rp.role_id = r.id AND rp.permission_id = video.id
        WHERE r.church_id IS NULL AND r.is_system = 1 AND r.code = 'member'
          AND v.membership_id IS NULL AND rp.role_id IS NULL
    """)
    op.execute("""
        INSERT INTO role_permissions (role_id, permission_id)
        SELECT r.id, p.id FROM roles r
        JOIN permissions p ON p.code IN ('media.video.view', 'media.audio.view')
        LEFT JOIN role_permissions rp ON rp.role_id = r.id AND rp.permission_id = p.id
        WHERE r.church_id IS NULL AND r.is_system = 1 AND r.code = 'member'
          AND rp.role_id IS NULL
    """)


def downgrade():
    # Existing grants cannot be distinguished from those added here.
    pass
