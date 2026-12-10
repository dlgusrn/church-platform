import pytest
from pydantic import ValidationError

from app.schemas.notice_audience import NoticeAudience


@pytest.mark.parametrize("data", [
    {}, {"church_ids": []}, {"church_ids": [0]}, {"church_ids": [-1]},
    {"all_churches": True, "church_ids": [1]}, {"all": True},
])
def test_invalid_selection_cannot_expand_to_all(data):
    with pytest.raises(ValidationError):
        NoticeAudience.model_validate(data)


def test_explicit_audiences():
    assert not NoticeAudience(all_churches=True).is_local(1)
    assert NoticeAudience(church_ids=[2, 1, 2]).church_ids == [1, 2]
    assert NoticeAudience(church_ids=[1]).is_local(1)
    assert not NoticeAudience(church_ids=[1]).is_local(2)
