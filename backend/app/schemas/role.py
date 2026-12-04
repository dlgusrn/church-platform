from pydantic import BaseModel, ConfigDict, Field


class RoleResponse(BaseModel):
    id: int
    code: str
    name: str
    is_system: bool
    permissions: list[str]


class RoleWrite(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")
    name: str = Field(min_length=1, max_length=100)
    permissions: set[str]
