"""Run via SSH stdin as root on the native pilot. Never print credentials or filenames."""
import json
import logging
import os
import pwd
import subprocess
import sys
from pathlib import Path
from urllib.parse import urlsplit


def check(env, client):
    for key in ("BASE_URL", "USERNAME", "PASSWORD", "VIDEO_ROOT", "AUDIO_ROOT"):
        state = "설정됨" if env.get("SYNOLOGY_" + key) else "미설정"
        if key == "AUDIO_ROOT" and "SYNOLOGY_AUDIO_ROOT" not in env:
            state = "기본값 /music"
        print(key, state)
    url, user, password = (env.get("SYNOLOGY_" + k, "") for k in ("BASE_URL", "USERNAME", "PASSWORD"))
    if not all((url, user, password)):
        print("NAS 접속 정보 누락")
        return False
    address = urlsplit(url)
    http_allowed = address.scheme == "http" and env.get("SYNOLOGY_ALLOW_HTTP") == "1"
    if ((address.scheme != "https" and not http_allowed) or not address.hostname
            or address.username is not None or address.query or address.fragment or address.port == 0):
        print("NAS 주소 및 HTTP 허용 여부 확인 필요. 로그인 시도 생략")
        return False
    nas = client(url.rstrip("/"), user, password, verify=True)
    ok = True
    try:
        with nas:
            print("File Station 로그인 성공")
            for label, folder in (("영상", env.get("SYNOLOGY_VIDEO_ROOT", "")),
                                  ("음원", env.get("SYNOLOGY_AUDIO_ROOT", "/music"))):
                if not folder.startswith("/") or ".." in folder.split("/"):
                    print(label, "폴더 설정 확인 필요")
                    ok = False
                    continue
                try:
                    nas.list_directory(folder, limit=1)
                    print(label, "폴더 조회 성공")
                except Exception:
                    print(label, "폴더 조회 실패. 경로와 읽기 권한 확인 필요")
                    ok = False
    except Exception:
        print("로그인 실패. 계정 또는 DSM 권한 확인 필요" if nas.reachable
              else "연결 실패. 주소, 통신, 인증서 또는 File Station 확인 필요")
        return False
    return ok


def main():
    pid = int(subprocess.check_output(["systemctl", "show", "-p", "MainPID", "--value", "church-pilot"]))
    if pid <= 0:
        print("church-pilot 실행 상태 확인 필요")
        return False
    entries = Path(f"/proc/{pid}/environ").read_bytes().decode().split("\0")
    state = next((x.split("=", 1)[1] for x in entries if x.startswith("STATE_DIRECTORY=")), "/var/lib/church-pilot")
    env = dict(item.split("=", 1) for item in entries if item.upper().startswith("SYNOLOGY_") and "=" in item)
    account = pwd.getpwnam("church-pilot")
    os.setgroups([])
    os.setgid(account.pw_gid)
    os.setuid(account.pw_uid)
    config = Path(state.split(":")[0]) / "nas.json"
    if config.exists():
        data = json.loads(config.read_text())
        env = {"SYNOLOGY_" + k.upper(): v for k,v in data["connection"].items()}
        env["SYNOLOGY_ALLOW_HTTP"] = "1" if data["allow_http"] else "0"
        print("관리자 웹에 저장된 설정 사용")
    sys.path.insert(0, "/opt/church-pilot")
    logging.disable(logging.CRITICAL)
    from app.services.video_sources.synology.client import SynologyFileStationClient
    return check({k.upper():v for k,v in env.items()}, SynologyFileStationClient)


if __name__ == "__main__":
    try:
        sys.exit(0 if main() else 1)
    except Exception as exc:
        print("진단 실행 실패", type(exc).__name__)
        sys.exit(2)
