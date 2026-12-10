"""Run the real API build on one booted simulator or connected iPhone."""
import argparse
import json
import os
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("target", choices=["sim", "phone"])
parser.add_argument("--device", help="Flutter device ID when several devices are connected")
parser.add_argument("--host", help="Mac LAN address for the physical iPhone")
args = parser.parse_args()
os.chdir(Path(__file__).resolve().parents[2])
devices = json.loads(subprocess.check_output(["flutter", "devices", "--machine"]))
matches = [d for d in devices if d.get("targetPlatform") == "ios"
           and d.get("emulator") == (args.target == "sim")
           and (not args.device or d["id"] == args.device)]
if len(matches) != 1:
    parser.error("flutter devices에서 연결을 확인하고 기기가 여러 대면 --device ID를 지정해주세요.")
host = args.host or "127.0.0.1"
if args.target == "phone" and not args.host:
    route = subprocess.run(["route", "-n", "get", "default"], capture_output=True, text=True)
    interface = next((line.split()[-1] for line in route.stdout.splitlines()
                      if line.strip().startswith("interface:")), None)
    host = subprocess.run(["ipconfig", "getifaddr", interface or "en0"],
                          capture_output=True, text=True).stdout.strip()
    if not host:
        parser.error("--host 옵션에 Mac의 Wi-Fi IP를 입력해주세요.")
url = f"http://{host}:8000"
print(f"{matches[0]['name']} → {url}", flush=True)
os.execvp("flutter", ["flutter", "run", "-d", matches[0]["id"], f"--dart-define=API_BASE_URL={url}"])
