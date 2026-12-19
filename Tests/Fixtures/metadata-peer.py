#!/usr/bin/env python3
"""Controlled stdio peer for the owned-subprocess lifecycle regression."""
import json
import os
import sys
from pathlib import Path

home = Path(os.environ["CODEX_HOME"])
(home / "peer.pid").write_text(str(os.getpid()))
for line in sys.stdin:
    request = json.loads(line)
    if "id" not in request:
        continue
    response = {"id": request["id"]}
    if request["method"] == "thread/list" and (home / "fail").exists():
        response["error"] = {"message": "Controlled inventory failure"}
    else:
        response["result"] = {"data": [], "nextCursor": None}
    print(json.dumps(response), flush=True)
