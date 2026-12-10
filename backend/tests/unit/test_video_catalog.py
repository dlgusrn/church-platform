from sqlalchemy import Integer, create_engine, event
from sqlalchemy.orm import Session

from app.models.video import Video
from app.schemas.video import VideoRead, VideoUpdate
from app.services.video_service import VideoService
from app.services.video_sources.synology.parser import infer_candidate
from app.services.video_sources.synology.service import SynologyImportService, _snapshots


def test_catalog_batch_lookup_and_undated_import(monkeypatch):
    engine = create_engine("sqlite://")
    # SQLite auto-increments only a primary key declared as INTEGER.
    with monkeypatch.context() as patch:
        patch.setattr(Video.__table__.c.id, "type", Integer())
        Video.__table__.create(engine)
    queries = []
    event.listen(engine, "before_cursor_execute", lambda conn, cur, sql, *args: queries.append(sql))
    with Session(engine) as db:
        service = SynologyImportService(db)
        files = [infer_candidate(f"행사/2014년/합창{i}.mp4") for i in range(205)]
        monkeypatch.setattr(service, "configured", lambda: True)
        monkeypatch.setattr(service, "_scan", lambda: files)
        catalog = service.catalog(1)
        token = catalog["snapshot_token"]
        try:
            assert len(catalog["candidates"]) == 205
            assert len(queries) == 1
            refs = [files[0].source_ref]
            result = service.import_candidates(1, token, refs)
            assert result["imported_count"] == 1
            video = VideoRead.model_validate(db.get(Video, result["items"][0]["video_id"]))
            assert video.recorded_at is None and not video.is_published
            assert service.videos.archive_for_church(1) == []
            assert service.import_candidates(1, token, refs)["already_imported_count"] == 1
            assert not service._imported_refs(2)
            legacy = db.get(Video, video.id)
            legacy.source_ref = "2026년/12/261201낮w_김영식.mp4"
            legacy.title = "낮w_김영식"
            shown = VideoService._video_response(legacy, public=True)
            assert shown.title == "261201낮w_김영식"
            assert shown.source_ref is None
            assert legacy.title == "낮w_김영식"
            legacy.title = "특별 예배"
            assert VideoService._video_response(legacy).title == "특별 예배"
            assert VideoUpdate(recorded_at=None).model_dump(exclude_unset=True) == {"recorded_at": None}
        finally:
            _snapshots.pop(token, None)
