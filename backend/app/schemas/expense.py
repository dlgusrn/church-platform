from datetime import date
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field


class Input(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


class CategoryInput(Input):
    name: str = Field(min_length=1, max_length=60)
    active: bool = True


class CategoryRead(CategoryInput):
    id: int


class Line(Input):
    category_id: int | None = Field(default=None, gt=0)
    category: str = Field(default="", max_length=60)
    description: str = Field(min_length=1, max_length=150)
    amount: int = Field(strict=True, ge=1, le=999_999_999_999)


class Document(Input):
    title: str = Field(min_length=1, max_length=150)
    spent_on: date = Field(ge=date(1900, 1, 1), le=date(2100, 12, 31))
    department: str = Field(default="", max_length=100)
    note: str = Field(default="", max_length=2000)
    items: list[Line] = Field(min_length=1, max_length=100)


class Revision(Document):
    version: int = Field(ge=1)


class Decision(Input):
    version: int = Field(ge=1)
    action: Literal["submit", "approve", "reject", "withdraw"]
    comment: str = Field(default="", max_length=500)


class ExpenseRead(Document):
    receipts: list[int]
    church_name: str
    id: int
    version: int
    author_name: str
    status: str
    total: int
    history: list[dict]
    actions: list[str]
