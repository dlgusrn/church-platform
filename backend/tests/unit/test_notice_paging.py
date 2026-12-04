from datetime import datetime

from sqlalchemy import create_engine
from sqlalchemy.orm import Session

from app.models.notice import Notice
from app.repositories.notice_repository import NoticeRepository


def test_pinned_order_and_page_boundaries() -> None:
    engine = create_engine("sqlite+pysqlite:///:memory:")
    Notice.metadata.create_all(engine)
    with Session(engine) as session:
        for identifier in range(1, 26):
            session.add(Notice(
                id=identifier,
                church_id=2 if identifier == 25 else 1,
                author_membership_id=1,
                title=str(identifier),
                content="본문",
                is_pinned=identifier == 1,
                published_at=datetime(2026, 1, 1),
            ))
        session.flush()
        repository = NoticeRepository(session)
        first = repository.list_for_church(1, limit=20)
        second = repository.list_for_church(1, offset=20, limit=20)
        assert [item.id for item in first + second] == [1, *range(24, 1, -1)]
        assert repository.list_for_church(1, limit=3) == first[:3]
        assert repository.list_for_church(1) == first + second
        assert repository.list_for_church(1, offset=24, limit=20) == []
