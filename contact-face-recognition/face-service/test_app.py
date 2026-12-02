import base64
import tempfile
import unittest
from pathlib import Path

import cv2
import numpy as np

import app as face_app


def _jpeg_base64(width=80, height=80):
    image = np.zeros((height, width, 3), dtype=np.uint8)
    ok, encoded = cv2.imencode(".jpg", image)
    if not ok:
        raise RuntimeError("could not encode jpeg")
    return base64.b64encode(encoded.tobytes()).decode("ascii")


class FaceServiceTest(unittest.TestCase):
    def setUp(self):
        self.client = face_app.app.test_client()
        self.original = (face_app.GALLERY, face_app.MODEL_PATH, face_app.LABELS_PATH)
        self.tmp = Path(tempfile.mkdtemp())
        face_app.GALLERY = self.tmp / "gallery"
        face_app.GALLERY.mkdir()
        face_app.MODEL_PATH = self.tmp / "model.yml"
        face_app.LABELS_PATH = self.tmp / "labels.json"
        face_app._recognizer = None
        face_app._labels = {}
        face_app._model_mtime = None

    def tearDown(self):
        face_app.GALLERY, face_app.MODEL_PATH, face_app.LABELS_PATH = self.original
        face_app._recognizer = None
        face_app._labels = {}
        face_app._model_mtime = None

    def test_health_does_not_need_a_key(self):
        response = self.client.get("/health")
        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.get_json()["ok"])

    def test_train_rejects_a_missing_key(self):
        response = self.client.post("/train", json={"people": []})
        self.assertEqual(response.status_code, 401)

    def test_blank_image_is_not_a_face(self):
        response = self.client.post(
            "/train",
            json={"people": [{"contactId": "003000000000001AAA", "imageBase64": _jpeg_base64()}]},
            headers={"X-API-Key": "dev-key"},
        )
        body = response.get_json()
        self.assertEqual(body["results"][0]["status"], "no-face")
        self.assertEqual(body["trained"], 0)

    def test_blank_frame_reports_no_face(self):
        response = self.client.post(
            "/recognize",
            json={"imageBase64": _jpeg_base64()},
            headers={"X-API-Key": "dev-key"},
        )
        body = response.get_json()
        self.assertFalse(body["matched"])
        self.assertEqual(body["reason"], "no-face")

    def test_recognize_without_a_model(self):
        original = face_app._largest_face
        face_app._largest_face = lambda color: np.zeros(face_app.FACE_SIZE, dtype=np.uint8)
        try:
            response = self.client.post(
                "/recognize",
                json={"imageBase64": _jpeg_base64()},
                headers={"X-API-Key": "dev-key"},
            )
        finally:
            face_app._largest_face = original
        body = response.get_json()
        self.assertFalse(body["matched"])
        self.assertEqual(body["reason"], "no-model")

    def test_bad_contact_id_is_rejected(self):
        response = self.client.post(
            "/train",
            json={"people": [{"contactId": "not-an-id", "imageBase64": _jpeg_base64()}]},
            headers={"X-API-Key": "dev-key"},
        )
        self.assertEqual(response.get_json()["results"][0]["status"], "bad-id")


if __name__ == "__main__":
    unittest.main()
