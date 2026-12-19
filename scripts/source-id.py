#!/usr/bin/env python3
"""Fingerprint production sources, resources and build tooling."""
import hashlib
from pathlib import Path

root = Path(__file__).resolve().parent.parent
paths = [root / p for p in ['Package.swift', 'app-version.json', 'scripts/build-app.sh',
                          'scripts/build-and-install.sh', 'scripts/distribution.py', 'scripts/source-id.py']]
for folder in ['Sources', 'Assets']:
    paths.extend(p for p in (root / folder).rglob('*') if p.is_file() and '__pycache__' not in p.parts)
digest = hashlib.sha256()
for path in sorted(paths):
    digest.update(str(path.relative_to(root)).encode() + b'\0' + path.read_bytes() + b'\0')
print(digest.hexdigest())
