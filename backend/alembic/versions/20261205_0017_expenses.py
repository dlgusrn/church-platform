"""Church expense documents."""
import sqlalchemy as sa
from alembic import op

revision = "20261205_0017"
down_revision = "20261205_0016"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "expenses",
        sa.Column("id", sa.BigInteger(), nullable=False),
        sa.Column("church_id", sa.BigInteger(), nullable=False),
        sa.Column("author_id", sa.BigInteger(), nullable=False),
        sa.Column("author_name", sa.String(100), nullable=False),
        sa.Column("title", sa.String(150), nullable=False),
        sa.Column("spent_on", sa.Date(), nullable=False),
        sa.Column("department", sa.String(100), nullable=False),
        sa.Column("note", sa.Text(), nullable=False),
        sa.Column("items", sa.JSON(), nullable=False),
        sa.Column("status", sa.String(16), nullable=False),
        sa.Column("version", sa.Integer(), nullable=False),
        sa.Column("history", sa.JSON(), nullable=False),
        sa.Column("created_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.Column("updated_at", sa.DateTime(), server_default=sa.func.now(), nullable=False),
        sa.PrimaryKeyConstraint("id", name="pk_expenses"),
        sa.ForeignKeyConstraint(["church_id"], ["churches.id"], name="fk_expenses_church_id"),
        sa.ForeignKeyConstraint(["author_id"], ["users.id"], name="fk_expenses_author_id"),
    )
    op.create_index("ix_expenses_author", "expenses", ["church_id", "author_id", "id"])
    op.create_index("ix_expenses_status", "expenses", ["church_id", "status", "id"])


def downgrade():
    op.drop_table("expenses")
