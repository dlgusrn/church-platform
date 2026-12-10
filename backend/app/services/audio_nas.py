from pathlib import PurePosixPath

import httpx
from fastapi import HTTPException

from app.services.nas_settings import get_settings
from app.core.exceptions import RequestValidationError
from app.services.video_sources.synology.client import SynologyError, SynologyFileStationClient

MIME = {".mp3": "audio/mpeg", ".m4a": "audio/mp4", ".aac": "audio/aac",
        ".wav": "audio/wav", ".flac": "audio/flac"}
PREFIX = "nas:"
PAGE = 100


def absolute(relative: str, *, file: bool = False) -> str:
    root = get_settings().synology_audio_root.rstrip("/")
    parts = relative.split("/") if relative else []
    if (not root.startswith("/") or ".." in root.split("/")
            or any(p in ("", ".", "..") or any(c in p for c in "\\\x00\r\n") for p in parts)
            or (file and PurePosixPath(relative).suffix.lower() not in MIME)
            or len(relative) > 2044):
        raise RequestValidationError("Invalid audio path")
    return "/".join([root, *parts])


def browse(folder: str, offset: int):
    path = absolute(folder)
    settings = get_settings()
    if not all((settings.synology_base_url, settings.synology_username, settings.synology_password)):
        raise HTTPException(503, "NAS 연결 설정을 확인해 주세요.")
    try:
        with SynologyFileStationClient(
            settings.synology_base_url, settings.synology_username, settings.synology_password,
            verify=settings.synology_tls_verify,
        ) as client:
            entries, total = client.list_directory(path, offset=offset, limit=PAGE)
    except (SynologyError, httpx.HTTPError, ValueError, KeyError, TypeError, AttributeError):
        raise HTTPException(503, "NAS 연결과 음성 폴더 읽기 권한을 확인해 주세요.") from None
    rows = []
    for entry in entries:
        if "/" in entry.name or entry.name.startswith((".", "@")):
            continue
        relative = "/".join(filter(None, (folder, entry.name)))
        try:
            if absolute(relative, file=not entry.is_dir) != entry.path:
                continue
        except RequestValidationError:
            continue
        rows.append(dict(name=entry.name, folder=entry.is_dir, path=relative))
    end = offset + len(entries)
    return dict(items=rows, next_offset=end if entries and end < total else None)
