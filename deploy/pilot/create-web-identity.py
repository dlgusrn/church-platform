"""Provision separate technical identities, only when explicitly run by the operator."""
import argparse
import os
import secrets
import sys
from pathlib import Path

sys.path.insert(0, '/opt/church-pilot')
from app.core.database import get_session_factory
from app.core.security import hash_password
from app.models import User
from app.services.platform_admin import ensure_contexts

parser = argparse.ArgumentParser(description='Create full-access web service identities')
parser.add_argument('--full-access-web-admin', type=int, nargs='+', required=True)
parser.add_argument('--output', type=Path, required=True)
args = parser.parse_args()
ids = sorted(set(args.full_access_web_admin))
if min(ids) <= 0:
    parser.error('positive member_admin.idx required')
os.umask(0o077)
with args.output.open('x') as output:
    try:
        with get_session_factory().begin() as session:
            output.write("""<?php
return [
    'base'=>'https://app.hyungulab.com',
    'assets'=>'/var/lib/sky0808net/app-ui',
    'admins'=>[
""")
            for idx in ids:
                email = 'web-' + secrets.token_hex(16) + '@example.org'
                password = secrets.token_urlsafe(48)
                actor = User(name=f'웹 관리 #{idx}', email=email,
                             password_hash=hash_password(password), is_platform_admin=True)
                session.add(actor)
                session.flush()
                ensure_contexts(session, actor)
                output.write(f"        {idx}=>['identifier'=>'{email}','password'=>'{password}'],\n")
            output.write("    ],\n];\n")
            output.flush()
            os.fsync(output.fileno())
    except BaseException:
        args.output.unlink(missing_ok=True)
        raise
