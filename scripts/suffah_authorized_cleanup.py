"""One-time Suffah reset: keep Firestore users, Gemini credentials and Firebase Auth."""
import json
import os
import sys
from pathlib import Path
from urllib import parse, request
import firebase_admin
from firebase_admin import credentials, firestore

PROJECT = "suffah-high-school"
BUCKET = "suffah-school-files"
KEEP = frozenset(("users", "ai_credentials"))
MARKER = Path("ops/authorized-suffah-reset-20261220.trigger")
MARKER_TEXT = "SUFFAH-ONLY-RESET-2026-12-20-PRESERVE-USERS-AND-AI-CREDENTIALS\n"
COMMIT_MESSAGE = "Authorize one-time Suffah remaining collection reset"

def check_target():
    if os.environ.get("GITHUB_REPOSITORY") != "yunusyosaf399/suffah_high_school":
        raise RuntimeError("Wrong GitHub repository")
    if os.environ.get("GITHUB_REF") != "refs/heads/main":
        raise RuntimeError("Only main may run cleanup")
    if os.environ.get("GITHUB_EVENT_NAME") != "push":
        raise RuntimeError("Not the authorized push event")
    if os.environ.get("RESET_COMMIT_MESSAGE") != COMMIT_MESSAGE:
        raise RuntimeError("One-time commit authorization missing")
    if os.environ.get("FIRESTORE_EMULATOR_HOST"):
        raise RuntimeError("Emulator mode forbidden")
    if not MARKER.is_file() or MARKER.read_text(encoding="utf-8") != MARKER_TEXT:
        raise RuntimeError("One-time marker missing or altered")
    account = json.loads(os.environ["SERVICE_ACCOUNT"])
    if account.get("project_id") != PROJECT:
        raise RuntimeError("Wrong Firebase project")
    aid = os.environ["CLOUDFLARE_ACCOUNT_ID"]
    if not aid.isalnum() or len(aid) > 64:
        raise RuntimeError("Invalid Cloudflare account")
    if not os.environ.get("CLOUDFLARE_API_TOKEN"):
        raise RuntimeError("Cloudflare token missing")
    return account, aid

def roots(db):
    return sorted(ref.id for ref in db.collections())

def protected_ids(db, collection):
    # Never read or print the credential or profile content.
    return frozenset(ref.id for ref in db.collection(collection).list_documents())

def r2_client(account_id):
    url = ("https://api.cloudflare.com/client/v4/accounts/" + account_id
           + "/r2/buckets/" + BUCKET + "/objects")
    token = os.environ["CLOUDFLARE_API_TOKEN"]
    def api(path, method="GET"):
        req = request.Request(path, method=method, headers={
            "Authorization": "Bearer " + token, "Accept": "application/json"})
        with request.urlopen(req, timeout=60) as response:
            raw = response.read()
        if not raw:
            return {}
        data = json.loads(raw)
        if data.get("success") is not True:
            raise RuntimeError("R2 API rejected operation")
        return data
    def objects():
        cursor = None
        seen = set()
        rows = []
        while True:
            query = {"per_page": 1000}
            if cursor:
                query["cursor"] = cursor
            page = api(url + "?" + parse.urlencode(query))
            entries = page.get("result")
            if not isinstance(entries, list):
                raise RuntimeError("Invalid R2 inventory response")
            for entry in entries:
                key = entry.get("key")
                if not isinstance(key, str) or not key:
                    raise RuntimeError("Invalid R2 key")
                rows.append(key)
            if len(rows) > 200000:
                raise RuntimeError("Too many R2 objects; stop")
            info = page.get("result_info") or {}
            if not info.get("is_truncated"):
                return rows
            cursor = info.get("cursor")
            if not cursor or cursor in seen:
                raise RuntimeError("Incomplete R2 pagination")
            seen.add(cursor)
    def remove(key):
        api(url + "/" + parse.quote(key, safe=""), "DELETE")
    return objects, remove

def main():
    account, aid = check_target()
    app = firebase_admin.initialize_app(credentials.Certificate(account), {"projectId": PROJECT})
    try:
        db = firestore.client(app)
        before = roots(db)
        if not KEEP.issubset(before):
            raise RuntimeError("Protected users/Gemini collection not present; stop")
        baseline = {name: protected_ids(db, name) for name in KEEP}
        if any(not ids for ids in baseline.values()):
            raise RuntimeError("Protected users/Gemini collection is empty; stop")
        list_objects, remove_object = r2_client(aid)
        keys = list_objects()  # Validate bucket access before Firestore modifications.
        targets = [name for name in before if name not in KEEP]
        if len(targets) > 500:
            raise RuntimeError("Unexpected Firestore collection count; stop")
        print("Verified Suffah project:", PROJECT, flush=True)
        print("Preserved collections:", ", ".join(sorted(KEEP)), flush=True)
        print("Protected user profiles:", len(baseline["users"]), flush=True)
        print("Protected Gemini documents:", len(baseline["ai_credentials"]), flush=True)
        print("Firestore roots to delete:", len(targets), flush=True)
        print("R2 objects to delete:", len(keys), flush=True)
        print("Firebase Authentication and GitHub secrets are untouched.", flush=True)
        for name in targets:
            count = db.recursive_delete(db.collection(name))
            print("Deleted Firestore collection", name, "docs", count, flush=True)
        for key in keys:
            remove_object(key)
        print("Deleted R2 objects:", len(keys), flush=True)
        remaining = [name for name in roots(db) if name not in KEEP]
        remaining_keys = list_objects()
        for name in KEEP:
            if protected_ids(db, name) != baseline[name]:
                raise RuntimeError("Protected document IDs changed")
        print("Unexpected Firestore roots remaining:", len(remaining), flush=True)
        print("R2 objects remaining:", len(remaining_keys), flush=True)
        if remaining:
            print("Unexpected root names:", ", ".join(remaining), flush=True)
            raise RuntimeError("Firestore cleanup incomplete; records may be recreated")
        if remaining_keys:
            raise RuntimeError("Cloudflare R2 cleanup incomplete")
        print("RESET VERIFIED: only Firestore users and ai_credentials remain.", flush=True)
    finally:
        firebase_admin.delete_app(app)

if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print("Cleanup stopped:", type(exc).__name__,
              str(exc) if isinstance(exc, RuntimeError) else "", flush=True)
        sys.exit(1)
