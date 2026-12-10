"""Optional legacy web broadcast ownership and app visit history."""
from alembic import op
import sqlalchemy as sa

revision = '20261208_0025'
down_revision = '20261208_0024'
branch_labels = depends_on = None


def upgrade():
    op.create_table('web_broadcasts',
        sa.Column('church_id', sa.BigInteger, primary_key=True),
        sa.Column('code', sa.String(16), nullable=False),
        sa.Column('source', sa.String(100)), sa.Column('broadcast_id', sa.BigInteger),
        sa.Column('previous_hash', sa.String(255)),
        sa.Column('checked_at', sa.DateTime, nullable=False),
        sa.PrimaryKeyConstraint('church_id', name="pk_web_broadcasts"),
        sa.UniqueConstraint('code', name="uq_web_broadcasts_code"))
    op.create_table('app_visits',
        sa.Column('id', sa.BigInteger().with_variant(sa.Integer, 'sqlite'), primary_key=True),
        sa.Column('church_id', sa.BigInteger, nullable=False),
        sa.Column('broadcast_id', sa.BigInteger, nullable=False),
        sa.Column('run_number', sa.Integer, nullable=False),
        sa.Column('user_id', sa.BigInteger, nullable=False),
        sa.Column('name', sa.String(160), nullable=False),
        sa.Column('entered_at', sa.DateTime, nullable=False),
        sa.Column('seen_at', sa.DateTime, nullable=False),
        sa.Column('pending', sa.Boolean, nullable=False),
        sa.PrimaryKeyConstraint('id', name="pk_app_visits"))
    op.create_index("ix_visit_latest",'app_visits',['broadcast_id','run_number','user_id','id'])
    op.create_index("ix_visit_export",'app_visits',['church_id','pending','id'])


def downgrade():
    op.drop_table('app_visits')
    op.drop_table('web_broadcasts')
