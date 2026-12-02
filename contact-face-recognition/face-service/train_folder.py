"""Learn faces from a folder, with no Salesforce involved.

Put one photo per person in face-service/sample-photos.
Name each file with a 15 or 18 character Salesforce Contact Id, for example:

    003000000000001AAA.jpg

Then, with the service already running:

    python train_folder.py
"""

import base64
import json
import os
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent
PHOTOS = ROOT / "sample-photos"
URL = os.environ.get("FACE_URL", "http://127.0.0.1:5000")
API_KEY = os.environ.get("FACE_API_KEY", "dev-key")


def main():
    people = []
    for path in sorted(PHOTOS.glob("*")):
        if path.suffix.lower() not in {".jpg", ".jpeg", ".png"}:
            continue
        people.append(
            {
                "contactId": path.stem,
                "imageBase64": base64.b64encode(path.read_bytes()).decode("ascii"),
            }
        )
    if not people:
        raise SystemExit(f"No photos found in {PHOTOS}")

    payload = json.dumps({"people": people}).encode("utf-8")
    request = urllib.request.Request(
        URL + "/train",
        data=payload,
        headers={"Content-Type": "application/json", "X-API-Key": API_KEY},
        method="POST",
    )
    with urllib.request.urlopen(request) as response:
        print(response.read().decode("utf-8"))


if __name__ == "__main__":
    main()
