"""EXPERIMENTAL: upload the VFX pack textures to Roblox with the Open Cloud Assets API.

Untested against the live API from the environment this was written in (no API key there):
the reliable route is Studio's Asset Manager > Bulk Import (see VFX.md). Use this if you want
the ids written into the game automatically.

Needs an Open Cloud API key with the "Assets" API (read + write) for your user or group:
    export ROBLOX_API_KEY=...                  # never commit this
    python vfx/tools/upload_assets.py --user 123456 [--only water_droplet,stud] [--dry-run]
    python vfx/tools/upload_assets.py --group 7890 ...

Images are uploaded as Decals. Particle/Beam textures need the decal's *image* id, so after each
upload the script asks the Asset Delivery API for the decal's image id. Results go to
vfx/asset_ids.json; then run make_luau_assets.py to bake them into VFXAssets.luau.
Meshes are not uploaded here: import vfx/meshes/*.obj with the 3D Importer / Bulk Import.
"""
from __future__ import annotations

import argparse
import json
import mimetypes
import os
import re
import sys
import time
import urllib.error
import urllib.request
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
API = "https://apis.roblox.com"


def request(method, url, key, body=None, headers=None):
    req = urllib.request.Request(url, data=body, method=method, headers={"x-api-key": key, **(headers or {})})
    with urllib.request.urlopen(req, timeout=60) as resp:
        return resp.read()


def multipart(fields, file_field, file_path):
    boundary = uuid.uuid4().hex
    parts = []
    for name, value in fields.items():
        parts.append(f"--{boundary}\r\nContent-Disposition: form-data; name=\"{name}\"\r\n\r\n{value}\r\n".encode())
    ctype = mimetypes.guess_type(str(file_path))[0] or "application/octet-stream"
    parts.append((f"--{boundary}\r\nContent-Disposition: form-data; name=\"{file_field}\"; "
                  f"filename=\"{file_path.name}\"\r\nContent-Type: {ctype}\r\n\r\n").encode())
    parts.append(file_path.read_bytes())
    parts.append(f"\r\n--{boundary}--\r\n".encode())
    return b"".join(parts), f"multipart/form-data; boundary={boundary}"


def upload_decal(key, creator, name, path):
    meta = {"assetType": "Decal", "displayName": f"VFX_{name}"[:50],
            "description": "Cannonball Jump Simulator VFX pack", "creationContext": {"creator": creator}}
    body, ctype = multipart({"request": json.dumps(meta)}, "fileContent", path)
    op = json.loads(request("POST", f"{API}/assets/v1/assets", key, body, {"Content-Type": ctype}))
    op_id = op.get("operationId") or op["path"].split("/")[-1]
    for _ in range(30):  # poll the long-running operation
        res = json.loads(request("GET", f"{API}/assets/v1/operations/{op_id}", key))
        if res.get("done"):
            if "error" in res:
                raise RuntimeError(res["error"])
            return res["response"]["assetId"]
        time.sleep(2)
    raise TimeoutError(f"upload of {name} did not finish")


def image_id_for_decal(key, decal_id):
    """Best effort: the decal's asset XML references the underlying image id."""
    try:
        loc = json.loads(request("GET", f"{API}/asset-delivery-api/v1/assetId/{decal_id}", key))
        xml = urllib.request.urlopen(loc["location"], timeout=60).read().decode("utf-8", "ignore")
        m = re.search(r"id=(\d+)", xml)
        return m.group(1) if m else None
    except Exception as exc:  # noqa: BLE001 - report and fall back
        print(f"    (could not resolve image id for decal {decal_id}: {exc})")
        return None


def main():
    ap = argparse.ArgumentParser()
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--user", help="your Roblox user id")
    g.add_argument("--group", help="group id (key must be a group key)")
    ap.add_argument("--only", help="comma-separated texture names")
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()
    key = os.environ.get("ROBLOX_API_KEY")
    if not key and not args.dry_run:
        sys.exit("Set ROBLOX_API_KEY (Open Cloud key with Assets read/write).")
    creator = {"userId": str(args.user)} if args.user else {"groupId": str(args.group)}
    manifest = json.loads((ROOT / "manifest.json").read_text())
    ids_path = ROOT / "asset_ids.json"
    ids = json.loads(ids_path.read_text()) if ids_path.exists() else {}
    only = set(args.only.split(",")) if args.only else None
    todo = [t for t in manifest["textures"] if (only is None or t["name"] in only) and t["name"] not in ids]
    print(f"{len(todo)} textures to upload ({len(ids)} already have ids)")
    for t in todo:
        path = ROOT / t["file"]
        if args.dry_run:
            print("  would upload", t["name"], path.stat().st_size, "bytes")
            continue
        try:
            decal = upload_decal(key, creator, t["name"], path)
            image = image_id_for_decal(key, decal)
            ids[t["name"]] = f"rbxassetid://{image or decal}"
            print(f"  {t['name']}: decal {decal} image {image or '?'}")
            ids_path.write_text(json.dumps(ids, indent=2, sort_keys=True) + "\n")  # save progress
        except urllib.error.HTTPError as e:
            print(f"  {t['name']}: HTTP {e.code} {e.read()[:300]!r}")
            if e.code in (401, 403):
                sys.exit("Key rejected: check the Assets API permission and creator.")
            if e.code == 429:
                time.sleep(30)
    print("done. Now run: python vfx/tools/make_luau_assets.py")


if __name__ == "__main__":
    main()
