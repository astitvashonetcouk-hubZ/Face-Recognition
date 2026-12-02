"""Ask the running service who is in one image file.

    python recognize_file.py path\\to\\frame.jpg
"""

import base64
import json
import os
import sys
import urllib.request

URL = os.environ.get("FACE_URL", "http://127.0.0.1:5000")
API_KEY = os.environ.get("FACE_API_KEY", "dev-key")


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python recognize_file.py path\\to\\frame.jpg")
    image = PathBytes(sys.argv[1])
    payload = json.dumps({"imageBase64": image}).encode("utf-8")
    request = urllib.request.Request(
        URL + "/recognize",
        data=payload,
        headers={"Content-Type": "application/json", "X-API-Key": API_KEY},
        method="POST",
    )
    with urllib.request.urlopen(request) as response:
        print(response.read().decode("utf-8"))


def PathBytes(path):
    with open(path, "rb") as handle:
        return base64.b64encode(handle.read()).decode("ascii")


if __name__ == "__main__":
    main()
