from pydantic import BaseModel, ConfigDict, Field, field_validator


class ChurchResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    code: str
    name: str


class ChurchProfile(BaseModel):
    model_config = ConfigDict(from_attributes=True, str_strip_whitespace=True, extra="forbid")

    name: str = Field(min_length=1, max_length=150)
    pastor: str | None = Field(default=None, max_length=100)
    phone: str | None = Field(default=None, max_length=32, pattern=r"^[0-9+(). -]+$")
    address: str | None = Field(default=None, max_length=255)
    introduction: str | None = Field(default=None, max_length=2000)

    @field_validator("phone")
    @classmethod
    def require_phone_digits(cls, value: str | None) -> str | None:
        if value and not any(char.isdigit() for char in value):
            raise ValueError("전화번호를 확인해 주세요.")
        return value

    @field_validator("pastor", "phone", "address", "introduction", mode="before")
    @classmethod
    def empty_as_none(cls, value):
        return None if isinstance(value, str) and not value.strip() else value


class ChurchDetail(ChurchProfile):
    id: int
    code: str
    can_edit: bool
    can_create: bool
