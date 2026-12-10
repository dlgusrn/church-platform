"""Private receipt images and church expense categories."""
import sqlalchemy as sa
from alembic import op

revision = "20261205_0018"
down_revision = "20261205_0017"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "expense_categories",
        sa.Column("id", sa.BigInteger(), nullable=False),
        sa.Column("church_id", sa.BigInteger(), nullable=False),
        sa.Column("name", sa.String(60), nullable=False),
        sa.Column("active", sa.Boolean(), nullable=False),
        sa.PrimaryKeyConstraint("id", name="pk_expense_categories"),
        sa.ForeignKeyConstraint(["church_id"], ["churches.id"], name="fk_expense_categories_church_id"),
        sa.UniqueConstraint("church_id", "name", name="uq_expense_category_name"),
    )
    op.create_table(
        "expense_receipts",
        sa.Column("id", sa.BigInteger(), nullable=False),
        sa.Column("expense_id", sa.BigInteger(), nullable=False),
        sa.Column("active", sa.Boolean(), nullable=False),
        sa.Column("image", sa.LargeBinary(16777215), nullable=False),
        sa.PrimaryKeyConstraint("id", name="pk_expense_receipts"),
        sa.ForeignKeyConstraint(["expense_id"], ["expenses.id"], name="fk_expense_receipts_expense_id", ondelete="CASCADE"),
    )
    op.create_index("ix_expense_receipts_expense_id", "expense_receipts", ["expense_id"])


def downgrade():
    op.drop_table("expense_receipts")
    op.drop_table("expense_categories")
