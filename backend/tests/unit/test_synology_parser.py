import pytest

from app.services.video_sources.synology.parser import infer_candidate, is_video_path, normalize_title


@pytest.mark.parametrize("path", ["주일예배/a.mp4", "청년부/a.mov", "foo/bar/baz/a.m4v", "2027여름수련회/a.mp4"])
def test_discovery_is_independent_of_folder_names(path: str) -> None:
    assert is_video_path(path)
    assert infer_candidate(path).source_ref == path


def test_folder_names_do_not_create_category_or_collection() -> None:
    item = infer_candidate("event-like/2026/01/20260104-message.mp4")
    assert item.category_suggestion is None
    assert item.collection_suggestion is None


@pytest.mark.parametrize("name", ["x/20260104-message.mp4", "x/message-20260104.mp4", "x/260104-message.mp4"])
def test_observed_filename_date_patterns_are_parsed(name: str) -> None:
    item = infer_candidate(name)
    assert item.inferred_recorded_at is not None
    assert "missing_recorded_at" not in item.review_reasons


def test_invalid_or_unknown_date_is_not_guessed() -> None:
    item = infer_candidate("x/20261340-message.mp4")
    assert item.inferred_recorded_at is None
    assert "missing_recorded_at" in item.review_reasons


def test_title_normalization_is_conservative() -> None:
    item = infer_candidate("x/20260104-message-final-1080p.mp4")
    assert item.inferred_title == "20260104-message-final-1080p"
    assert "ambiguous_title" not in item.review_reasons


def test_empty_normalization_falls_back_to_original_stem() -> None:
    title, fallback = normalize_title("20260104")
    assert title == "20260104"
    assert fallback is True
    assert "ambiguous_title" in infer_candidate("x/20260104.mp4").review_reasons


@pytest.mark.parametrize("path", ["a.txt", "a.sfk", ".hidden.mp4", "../escape.mp4", "/outside.mp4"])
def test_ignore_and_confinement(path: str) -> None:
    if path in {"../escape.mp4", "/outside.mp4"}:
        with pytest.raises(ValueError):
            infer_candidate(path)
    else:
        assert not is_video_path(path)


@pytest.mark.parametrize(("path", "expected"), [
    ("2.행사/20주년행사(2011년)/20주년행사(2011년11월25일).mp4", "2011-11-25"),
    ("행사(2024년 2월 9일).mp4", "2024-02-09"),
    ("행사(2023년2월29일).mp4", None),
    ("2.행사/22주년행사(2014년)/합창.mp4", None),
])
def test_event_dates(path, expected):
    recorded = infer_candidate(path).inferred_recorded_at
    assert (recorded.date().isoformat() if recorded else None) == expected


@pytest.mark.parametrize("stem", ["261201기도w", "261201낮w_김영식", "261201밤w", "20261201-설교"])
def test_sermon_date_stays_in_title(stem):
    from app.services.video_sources.synology.parser import dated_title

    item = infer_candidate(f"1.설교보기/2026년/12/{stem}.mp4")
    assert item.inferred_title == stem
    assert item.inferred_recorded_at.date().isoformat() == "2026-12-01"
    assert dated_title(stem, normalize_title(stem)[0]) == stem
    assert dated_title(stem, "직접 수정한 제목") == "직접 수정한 제목"
