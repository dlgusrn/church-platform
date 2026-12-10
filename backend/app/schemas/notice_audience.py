from typing import Self

from pydantic import BaseModel, ConfigDict, Field, PositiveInt, model_validator


class NoticeAudience(BaseModel):
    model_config = ConfigDict(extra="forbid")

    all_churches: bool = False
    church_ids: list[PositiveInt] = Field(default_factory=list)

    @model_validator(mode="after")
    def validate_selection(self) -> Self:
        if self.all_churches == bool(self.church_ids):
            raise ValueError("Select all churches or at least one specific church")
        self.church_ids = sorted(set(self.church_ids))
        return self

    def is_local(self, church_id: int) -> bool:
        return self.church_ids == [church_id]
