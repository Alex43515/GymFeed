import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

from google_play_release import publish_bundle


class InternalPublishTests(unittest.TestCase):
    def test_internal_commit_preserves_review_and_updates_only_internal_track(self):
        session = Mock()
        response = Mock(ok=True)
        response.json.return_value = {"versionCode": "244"}
        session.post.return_value = response
        session.put.return_value = response
        production = Mock(ok=True)
        production.json.return_value = {"track": "production", "releases": [
            {"versionCodes": ["243"], "status": "completed"}]}
        internal = Mock(ok=True)
        internal.json.return_value = {"track": "internal", "releases": [
            {"versionCodes": ["244"], "status": "completed"}]}
        session.get.side_effect = [production, production, internal]
        with tempfile.TemporaryDirectory() as directory:
            bundle = Path(directory) / "fixture.aab"
            bundle.write_bytes(b"test-only")
            with patch("google_play_release._session", return_value=session), patch(
                "google_play_release._create_edit", return_value="fixture-edit"
            ):
                code = publish_bundle(Path("fixture.json"), "test.package", bundle,
                                      "internal", "Fixture internal 244")
        self.assertEqual(code, 244)
        session.put.assert_called_once()
        url = session.put.call_args.args[0]
        self.assertTrue(url.endswith("/tracks/internal"))
        payload = session.put.call_args.kwargs["json"]
        self.assertEqual(payload["track"], "internal")
        self.assertEqual(payload["releases"][0]["versionCodes"], ["244"])
        self.assertEqual(session.post.call_args.kwargs["params"], {
            "changesInReviewBehavior": "ERROR_IF_IN_REVIEW",
        })
        session.delete.assert_called_once()


if __name__ == "__main__":
    unittest.main()
