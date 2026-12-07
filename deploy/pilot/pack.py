"""Build a clean deployment archive from the working tree, including new source files."""
import tarfile
from pathlib import Path

here = Path(__file__).resolve().parent
backend = here.parents[1] / "backend"
output = backend.parent / "build" / "church-pilot.tar.gz"
output.parent.mkdir(exist_ok=True)
files = [backend / name for name in ("requirements.txt", "alembic.ini", "alembic/script.py.mako")]
for folder in ("app", "alembic"):
    files.extend(sorted((backend / folder).rglob("*.py")))
files.extend(backend / "app/admin_web" / name for name in ("admin.js", "admin.css", "index.html"))
with tarfile.open(output, "w:gz") as archive:
    for path in files:
        if not path.is_file() or path.resolve() != path:
            raise ValueError(path)
        archive.add(path, path.relative_to(backend))
    for name in ("Dockerfile", ".dockerignore", "compose.json", "initialize.py", "start.sh",
                 "app.hyungulab.com.conf", "README.md"):
        archive.add(here / name, name)
print(output)
