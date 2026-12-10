"""Build a clean deployment archive from the working tree, including new source files."""
from io import BytesIO
import argparse
import tarfile
from pathlib import Path

here = Path(__file__).resolve().parent
backend = here.parents[1] / "backend"
parser = argparse.ArgumentParser()
parser.add_argument("--native", action="store_true", help="Apache + systemd + existing MySQL")
native = parser.parse_args().native
output = backend.parent / "build" / ("church-native.tar.gz" if native else "church-pilot.tar.gz")
output.parent.mkdir(exist_ok=True)
files = [backend / name for name in ("requirements.txt", "alembic.ini", "alembic/script.py.mako")]
for folder in ("app", "alembic"):
    files.extend(sorted((backend / folder).rglob("*.py")))
files.extend(backend / "app/admin_web" / name for name in ("admin.js", "admin.css", "index.html", "church-logo.png"))
def server_file(entry):
    # Do not carry Mac user IDs or local permissions onto the server.
    entry.uid = entry.gid = 0
    entry.uname = entry.gname = "root"
    entry.mode = 0o644
    return entry


with tarfile.open(output, "w:gz") as archive:
    for path in files:
        if not path.is_file() or path.resolve() != path:
            raise ValueError(path)
        archive.add(path, path.relative_to(backend), filter=server_file)
    archive.add(here / "initialize.py", "initialize.py", filter=server_file)
    if native:
        for name in ("church-pilot.service", "install.sh", "check.sh", "README.md"):
            archive.add(here / "native" / name, name, filter=server_file)
    else:
        for name in ("Dockerfile", ".dockerignore", "compose.json", "start.sh", "README.md"):
            archive.add(here / name, name, filter=server_file)
    config = "app.hyungulab.com.conf"
    data = (here / config).read_bytes()
    if native:
        data = data.replace(b":18080/", b":18081/")
    entry = tarfile.TarInfo(config)
    entry.size = len(data)
    archive.addfile(entry, BytesIO(data))
print(output)
