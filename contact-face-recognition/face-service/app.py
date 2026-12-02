"""Face service for Salesforce Contacts.

Salesforce does not compare faces. This small web app does.

  POST /train       learn Contact photos
  POST /recognize   compare one camera frame with what was learned

OpenCV LBPH turns a grayscale face into a texture pattern. A smaller
distance means the live face is closer to a learned Contact.
"""

import base64
import json
import os
import re
from pathlib import Path

import cv2
import numpy as np
from flask import Flask, jsonify, request

ROOT = Path(__file__).resolve().parent
GALLERY = ROOT / "data" / "gallery"
MODEL_PATH = ROOT / "data" / "model.yml"
LABELS_PATH = ROOT / "data" / "labels.json"
GALLERY.mkdir(parents=True, exist_ok=True)

API_KEY = os.environ.get("FACE_API_KEY", "dev-key")
MAX_DISTANCE = float(os.environ.get("MAX_DISTANCE", "80"))
FACE_SIZE = (200, 200)
SALESFORCE_ID = re.compile(r"^[a-zA-Z0-9]{15,18}$")

app = Flask(__name__)
_cascade = cv2.CascadeClassifier(
    cv2.data.haarcascades + "haarcascade_frontalface_default.xml"
)
_recognizer = None
_labels = {}
_model_mtime = None


def _require_key():
    if request.headers.get("X-API-Key") != API_KEY:
        return jsonify({"error": "Missing or wrong X-API-Key header."}), 401
    return None


def _new_recognizer():
    if not hasattr(cv2, "face"):
        raise RuntimeError(
            "LBPH is missing. Install opencv-contrib-python, not opencv-python."
        )
    return cv2.face.LBPHFaceRecognizer_create(
        radius=1, neighbors=8, grid_x=8, grid_y=8
    )


def _decode(image_base64):
    try:
        raw = base64.b64decode(image_base64, validate=False)
    except Exception:
        return None
    if not raw:
        return None
    arr = np.frombuffer(raw, dtype=np.uint8)
    return cv2.imdecode(arr, cv2.IMREAD_COLOR)


def _largest_face(color):
    """Find the biggest face rectangle and return a prepared grayscale crop."""
    gray = cv2.cvtColor(color, cv2.COLOR_BGR2GRAY)
    boxes = _cascade.detectMultiScale(
        gray, scaleFactor=1.1, minNeighbors=5, minSize=(60, 60)
    )
    if len(boxes) == 0:
        return None
    x, y, w, h = max(boxes, key=lambda box: box[2] * box[3])
    crop = gray[y : y + h, x : x + w]
    crop = cv2.resize(crop, FACE_SIZE)
    return cv2.equalizeHist(crop)


def _samples(face):
    """One stored photo is a thin lesson. A few lighting copies give LBPH more to learn."""
    brighter = cv2.convertScaleAbs(face, alpha=1.2, beta=15)
    darker = cv2.convertScaleAbs(face, alpha=0.8, beta=-15)
    return [face, cv2.flip(face, 1), brighter, darker]


def _rebuild():
    images = []
    labels = []
    label_map = {}
    number = 0
    for path in sorted(GALLERY.glob("*.jpg")):
        face = cv2.imread(str(path), cv2.IMREAD_GRAYSCALE)
        if face is None:
            continue
        face = cv2.resize(face, FACE_SIZE)
        label_map[str(number)] = path.stem
        for sample in _samples(face):
            images.append(sample)
            labels.append(number)
        number += 1

    if not images:
        if MODEL_PATH.exists():
            MODEL_PATH.unlink()
        if LABELS_PATH.exists():
            LABELS_PATH.unlink()
        return 0

    recognizer = _new_recognizer()
    recognizer.train(images, np.array(labels))
    recognizer.write(str(MODEL_PATH))
    LABELS_PATH.write_text(json.dumps(label_map), encoding="utf-8")
    global _recognizer, _labels, _model_mtime
    _recognizer = None
    _labels = {}
    _model_mtime = None
    return number


def _load_model():
    global _recognizer, _labels, _model_mtime
    if not MODEL_PATH.exists() or not LABELS_PATH.exists():
        return None, {}
    mtime = MODEL_PATH.stat().st_mtime
    if _recognizer is not None and _model_mtime == mtime:
        return _recognizer, _labels
    recognizer = _new_recognizer()
    recognizer.read(str(MODEL_PATH))
    _recognizer = recognizer
    _labels = json.loads(LABELS_PATH.read_text(encoding="utf-8"))
    _model_mtime = mtime
    return _recognizer, _labels


@app.get("/health")
def health():
    learned = len(list(GALLERY.glob("*.jpg")))
    return jsonify(
        {
            "ok": True,
            "learnedContacts": learned,
            "maxDistance": MAX_DISTANCE,
        }
    )


@app.post("/train")
def train():
    denied = _require_key()
    if denied:
        return denied
    body = request.get_json(silent=True) or {}
    people = body.get("people") or []
    results = []
    for person in people:
        contact_id = str(person.get("contactId") or "")
        if not SALESFORCE_ID.fullmatch(contact_id):
            results.append({"contactId": contact_id, "status": "bad-id"})
            continue
        color = _decode(person.get("imageBase64"))
        if color is None:
            results.append({"contactId": contact_id, "status": "unreadable"})
            continue
        face = _largest_face(color)
        if face is None:
            results.append({"contactId": contact_id, "status": "no-face"})
            continue
        cv2.imwrite(str(GALLERY / f"{contact_id}.jpg"), face)
        results.append({"contactId": contact_id, "status": "learned"})

    trained = _rebuild()
    return jsonify({"trained": trained, "results": results})


@app.post("/recognize")
def recognize():
    denied = _require_key()
    if denied:
        return denied
    body = request.get_json(silent=True) or {}
    color = _decode(body.get("imageBase64"))
    if color is None:
        return jsonify({"matched": False, "reason": "unreadable", "contactId": None})

    face = _largest_face(color)
    if face is None:
        return jsonify({"matched": False, "reason": "no-face", "contactId": None})

    recognizer, labels = _load_model()
    if recognizer is None:
        return jsonify({"matched": False, "reason": "no-model", "contactId": None})

    label, distance = recognizer.predict(face)
    distance = round(float(distance), 2)
    matched = distance <= MAX_DISTANCE
    contact_id = labels.get(str(label))
    # A rejected guess stays on this server. Salesforce only receives an Id when it passed.
    app.logger.info(
        "distance=%s cutoff=%s matched=%s", distance, MAX_DISTANCE, matched
    )
    return jsonify(
        {
            "matched": matched,
            "contactId": contact_id if matched else None,
            "distance": distance,
            "threshold": MAX_DISTANCE,
            "reason": "match" if matched else "below-cutoff",
        }
    )


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", "5000")), debug=False)
