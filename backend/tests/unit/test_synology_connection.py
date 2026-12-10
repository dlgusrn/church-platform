from types import SimpleNamespace

import httpx
import pytest

from app.services.video_sources.synology import service
from app.services.video_sources.synology.client import SynologyFileStationClient


@pytest.mark.parametrize("stage", ["example", "network", "login", "folder", "success"])
def test_connection_reports_last_completed_stage(monkeypatch, stage):
    settings = SimpleNamespace(
        synology_base_url="https://nas.example.com:5001" if stage == "example" else "https://nas.test",
        synology_username="fixture", synology_password="fixture",
        synology_video_root="/videos", synology_tls_verify=True,
    )
    monkeypatch.setattr(service, "get_settings", lambda: settings)
    calls = []

    def respond(request):
        method = request.url.params["method"]
        calls.append(method)
        if stage == "network":
            raise httpx.ConnectTimeout("unavailable")
        if method == "query":
            data = {name: {"path": "entry.cgi", "maxVersion": 2}
                    for name in ("SYNO.API.Auth", "SYNO.FileStation.List")}
        elif method == "login":
            if stage == "login":
                return httpx.Response(200, json={"success": False})
            data = {"sid": "fixture"}
        elif method == "list":
            if stage == "folder":
                return httpx.Response(403)
            data = {"files": [], "total": 0}
        else:
            data = {}
        return httpx.Response(200, json={"success": True, "data": data})

    original = httpx.Client
    monkeypatch.setattr(httpx, "Client", lambda **kw: original(transport=httpx.MockTransport(respond), **kw))
    result = service.SynologyImportService(None, SynologyFileStationClient).connection_test()
    assert result == {
        "configured": stage != "example",
        "reachable": stage in ("login", "folder", "success"),
        "authenticated": stage in ("folder", "success"),
        "root_accessible": stage == "success",
    }
    if stage == "example":
        assert not calls
    if stage in ("folder", "success"):
        assert calls[-1] == "logout"
