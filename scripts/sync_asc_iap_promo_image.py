#!/usr/bin/env python3
"""Upload the 1024x1024 Ag47+ Promoted In-App Purchase image once IAP 6845508351 clears WAITING_FOR_REVIEW."""

import hashlib
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
from sync_asc_9locales import api, build_token  # noqa: E402

IAP_ID = "6845508351"
IMG_PATH = ROOT / "launch-kit/05_asc_marketing_assets/ag47plus_iap_promotion_1024x1024.png"


def main() -> int:
    tok = build_token()
    _, iap = api(tok, "GET", f"/v2/inAppPurchases/{IAP_ID}")
    state = iap["data"]["attributes"]["state"]
    print(f"IAP {IAP_ID} state: {state}")
    if state in ("WAITING_FOR_REVIEW", "IN_REVIEW"):
        print("IAP is currently locked in Apple review. Re-run this script once 1.0 clears review.")
        return 0

    raw = IMG_PATH.read_bytes()
    st, res = api(tok, "POST", "/v1/inAppPurchaseImages", {
        "data": {
            "type": "inAppPurchaseImages",
            "attributes": {"fileSize": len(raw), "fileName": IMG_PATH.name},
            "relationships": {"inAppPurchase": {"data": {"type": "inAppPurchases", "id": IAP_ID}}},
        }
    })
    img_id = res["data"]["id"]
    for op in res["data"]["attributes"]["uploadOperations"]:
        chunk = raw[op["offset"]:op["offset"] + op["length"]]
        headers = {h["name"]: h["value"] for h in op.get("requestHeaders", [])}
        req = urllib.request.Request(op["url"], data=chunk, method=op["method"], headers=headers)
        with urllib.request.urlopen(req, timeout=60) as resp:
            assert 200 <= resp.status < 300, f"Upload failed: {resp.status}"
    md5 = hashlib.md5(raw).hexdigest()
    st2, _ = api(tok, "PATCH", f"/v1/inAppPurchaseImages/{img_id}", {
        "data": {"type": "inAppPurchaseImages", "id": img_id, "attributes": {"sourceFileChecksum": md5, "uploaded": True}}
    })
    print(f"UPLOADED Ag47+ 1024x1024 Promoted IAP Image -> HTTP {st2} (id={img_id})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
