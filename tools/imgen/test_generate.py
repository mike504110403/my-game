"""Unit tests for tools/imgen/generate.py.

Run with: python3 -m unittest discover tools/imgen

No test in this module makes a real network call. API interaction is
exercised via mocked urllib.request.urlopen / fixture JSON.
"""

import base64
import json
import io
import unittest
import unittest.mock
from pathlib import Path
import tempfile
import shutil
import urllib.error

import generate


def write_json(path, data):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f)


class TempDirCase(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)


class ValidateManifestTests(TempDirCase):
    def _valid_manifest(self):
        return {
            "defaults": {"style_suffix": "dark ink etching", "reference_image": None},
            "images": [
                {"id": "a", "prompt": "a raven", "out": "out/a.png"},
                {"id": "b", "prompt": "a skull", "out": "out/b.png"},
            ],
        }

    def test_valid_manifest_passes(self):
        data = self._valid_manifest()
        # should not raise
        generate.validate_manifest(data)

    def test_missing_prompt_field_is_rejected(self):
        """Mutation guard: an image entry missing 'prompt' must fail validation."""
        data = self._valid_manifest()
        del data["images"][0]["prompt"]
        with self.assertRaises(generate.ManifestError):
            generate.validate_manifest(data)

    def test_missing_id_field_is_rejected(self):
        data = self._valid_manifest()
        del data["images"][0]["id"]
        with self.assertRaises(generate.ManifestError):
            generate.validate_manifest(data)

    def test_missing_out_field_is_rejected(self):
        data = self._valid_manifest()
        del data["images"][0]["out"]
        with self.assertRaises(generate.ManifestError):
            generate.validate_manifest(data)

    def test_empty_images_list_is_rejected(self):
        data = self._valid_manifest()
        data["images"] = []
        with self.assertRaises(generate.ManifestError):
            generate.validate_manifest(data)

    def test_missing_images_key_is_rejected(self):
        data = {"defaults": {}}
        with self.assertRaises(generate.ManifestError):
            generate.validate_manifest(data)

    def test_duplicate_ids_are_rejected(self):
        data = self._valid_manifest()
        data["images"][1]["id"] = "a"
        with self.assertRaises(generate.ManifestError):
            generate.validate_manifest(data)

    def test_non_dict_root_is_rejected(self):
        with self.assertRaises(generate.ManifestError):
            generate.validate_manifest(["not", "a", "dict"])


class LoadManifestTests(TempDirCase):
    def test_load_manifest_from_file(self):
        manifest_path = self.tmp / "manifest.json"
        write_json(
            manifest_path,
            {
                "defaults": {"style_suffix": "ink", "reference_image": None},
                "images": [{"id": "a", "prompt": "p", "out": "out/a.png"}],
            },
        )
        data = generate.load_manifest(manifest_path)
        self.assertEqual(len(data["images"]), 1)

    def test_load_manifest_missing_prompt_raises(self):
        """End-to-end mutation guard through the public load_manifest entrypoint."""
        manifest_path = self.tmp / "manifest.json"
        write_json(
            manifest_path,
            {
                "defaults": {},
                "images": [{"id": "a", "out": "out/a.png"}],
            },
        )
        with self.assertRaises(generate.ManifestError):
            generate.load_manifest(manifest_path)

    def test_load_manifest_bad_json_raises(self):
        manifest_path = self.tmp / "manifest.json"
        with open(manifest_path, "w") as f:
            f.write("{not valid json")
        with self.assertRaises(json.JSONDecodeError):
            generate.load_manifest(manifest_path)


class BuildPromptTests(unittest.TestCase):
    def test_appends_style_suffix(self):
        item = {"prompt": "a raven"}
        defaults = {"style_suffix": "dark ink etching"}
        self.assertEqual(
            generate.build_prompt(item, defaults), "a raven dark ink etching"
        )

    def test_no_style_suffix_returns_prompt_unchanged(self):
        item = {"prompt": "a raven"}
        defaults = {"style_suffix": ""}
        self.assertEqual(generate.build_prompt(item, defaults), "a raven")

    def test_missing_style_suffix_key_defaults_to_prompt_unchanged(self):
        item = {"prompt": "a raven"}
        defaults = {}
        self.assertEqual(generate.build_prompt(item, defaults), "a raven")


class ResolveOutPathTests(TempDirCase):
    def test_relative_path_resolved_against_manifest_dir(self):
        manifest_path = self.tmp / "manifest.json"
        item = {"out": "out/a.png"}
        result = generate.resolve_out_path(item, manifest_path)
        self.assertEqual(result, (self.tmp / "out" / "a.png").resolve())

    def test_absolute_path_used_as_is(self):
        item = {"out": "/tmp/absolute/a.png"}
        manifest_path = self.tmp / "manifest.json"
        result = generate.resolve_out_path(item, manifest_path)
        self.assertEqual(result, Path("/tmp/absolute/a.png"))


class ReadApiKeyTests(TempDirCase):
    def test_strips_whitespace(self):
        key_path = self.tmp / "api-key"
        with open(key_path, "w") as f:
            f.write("  MY-SECRET-KEY  \n")
        self.assertEqual(generate.read_api_key(key_path), "MY-SECRET-KEY")

    def test_missing_file_raises(self):
        with self.assertRaises(FileNotFoundError):
            generate.read_api_key(self.tmp / "does-not-exist")

    def test_empty_file_raises(self):
        key_path = self.tmp / "api-key"
        key_path.write_text("   \n")
        with self.assertRaises(ValueError):
            generate.read_api_key(key_path)


class BuildRequestBodyTests(TempDirCase):
    def test_text_only_request(self):
        body = generate.build_request_body("a raven")
        self.assertEqual(
            body, {"contents": [{"parts": [{"text": "a raven"}]}]}
        )

    def test_request_with_reference_image_embeds_base64(self):
        ref_path = self.tmp / "ref.png"
        raw_bytes = b"\x89PNG\r\n\x1a\nFAKE"
        ref_path.write_bytes(raw_bytes)

        body = generate.build_request_body("a raven", reference_image_path=ref_path)

        parts = body["contents"][0]["parts"]
        self.assertEqual(parts[0], {"text": "a raven"})
        self.assertIn("inline_data", parts[1])
        self.assertEqual(parts[1]["inline_data"]["mime_type"], "image/png")
        decoded = base64.b64decode(parts[1]["inline_data"]["data"])
        self.assertEqual(decoded, raw_bytes)


class ParseResponseTests(unittest.TestCase):
    def _fixture_response(self, b64_data):
        return {
            "candidates": [
                {
                    "content": {
                        "parts": [
                            {
                                "inlineData": {
                                    "mimeType": "image/png",
                                    "data": b64_data,
                                }
                            }
                        ],
                        "role": "model",
                    }
                }
            ]
        }

    def test_extracts_image_bytes(self):
        raw = b"\x89PNG\r\n\x1a\nSOMEDATA"
        encoded = base64.b64encode(raw).decode("ascii")
        response = self._fixture_response(encoded)
        result = generate.parse_response(response)
        self.assertEqual(result, raw)

    def test_no_candidates_raises(self):
        with self.assertRaises(ValueError):
            generate.parse_response({"candidates": []})

    def test_missing_candidates_key_raises(self):
        with self.assertRaises(ValueError):
            generate.parse_response({})

    def test_text_only_part_raises(self):
        response = {
            "candidates": [
                {"content": {"parts": [{"text": "I cannot generate that image."}]}}
            ]
        }
        with self.assertRaises(ValueError):
            generate.parse_response(response)


class CallGeminiApiTests(unittest.TestCase):
    def _make_http_response(self, payload_dict):
        body = json.dumps(payload_dict).encode("utf-8")
        return io.BytesIO(body)

    def test_success_returns_bytes(self):
        raw = b"PNGDATA"
        encoded = base64.b64encode(raw).decode("ascii")
        payload = {
            "candidates": [
                {"content": {"parts": [{"inlineData": {"data": encoded}}]}}
            ]
        }

        fake_resp = unittest.mock.MagicMock()
        fake_resp.read.return_value = json.dumps(payload).encode("utf-8")
        fake_resp.__enter__.return_value = fake_resp
        fake_resp.__exit__.return_value = False

        with unittest.mock.patch(
            "generate.urllib.request.urlopen", return_value=fake_resp
        ) as mock_urlopen:
            result = generate.call_gemini_api("a raven", "fake-key")

        self.assertEqual(result, raw)
        mock_urlopen.assert_called_once()
        # header sanity: key must be sent via x-goog-api-key, never in body/url
        sent_request = mock_urlopen.call_args[0][0]
        self.assertEqual(sent_request.get_header("X-goog-api-key"), "fake-key")
        self.assertNotIn("fake-key", sent_request.full_url)

    def test_retries_once_on_429_then_succeeds(self):
        raw = b"PNGDATA"
        encoded = base64.b64encode(raw).decode("ascii")
        payload = {
            "candidates": [
                {"content": {"parts": [{"inlineData": {"data": encoded}}]}}
            ]
        }
        fake_resp = unittest.mock.MagicMock()
        fake_resp.read.return_value = json.dumps(payload).encode("utf-8")
        fake_resp.__enter__.return_value = fake_resp
        fake_resp.__exit__.return_value = False

        http_error = urllib.error.HTTPError(
            url="x", code=429, msg="rate limited", hdrs=None, fp=None
        )

        with unittest.mock.patch(
            "generate.urllib.request.urlopen",
            side_effect=[http_error, fake_resp],
        ) as mock_urlopen, unittest.mock.patch("generate.time.sleep"):
            result = generate.call_gemini_api("a raven", "fake-key")

        self.assertEqual(result, raw)
        self.assertEqual(mock_urlopen.call_count, 2)

    def test_raises_after_exceeding_retry_budget(self):
        http_error = urllib.error.HTTPError(
            url="x", code=429, msg="rate limited", hdrs=None, fp=None
        )
        with unittest.mock.patch(
            "generate.urllib.request.urlopen",
            side_effect=[http_error, http_error],
        ), unittest.mock.patch("generate.time.sleep"):
            with self.assertRaises(urllib.error.HTTPError):
                generate.call_gemini_api("a raven", "fake-key")

    def test_non_429_http_error_is_not_retried(self):
        http_error = urllib.error.HTTPError(
            url="x", code=500, msg="server error", hdrs=None, fp=None
        )
        with unittest.mock.patch(
            "generate.urllib.request.urlopen", side_effect=[http_error]
        ) as mock_urlopen:
            with self.assertRaises(urllib.error.HTTPError):
                generate.call_gemini_api("a raven", "fake-key")
        mock_urlopen.assert_called_once()


class MainDryRunTests(TempDirCase):
    def setUp(self):
        super().setUp()
        self.manifest_path = self.tmp / "manifest.json"
        write_json(
            self.manifest_path,
            {
                "defaults": {"style_suffix": "dark ink etching", "reference_image": None},
                "images": [
                    {"id": "a", "prompt": "a raven", "out": "out/a.png"},
                    {"id": "b", "prompt": "a skull", "out": "out/b.png"},
                ],
            },
        )
        self.key_path = self.tmp / "api-key"
        self.key_path.write_text("fake-key\n")

    def test_dry_run_lists_images_and_exits_zero(self):
        with unittest.mock.patch.object(generate, "API_KEY_PATH", self.key_path):
            with unittest.mock.patch("generate.call_gemini_api") as mock_call:
                out = io.StringIO()
                with unittest.mock.patch("sys.stdout", out):
                    code = generate.main(
                        ["--manifest", str(self.manifest_path), "--dry-run"]
                    )
        self.assertEqual(code, 0)
        mock_call.assert_not_called()
        output = out.getvalue()
        self.assertIn("a", output)
        self.assertIn("b", output)
        self.assertIn("2", output)

    def test_dry_run_fails_when_key_file_missing(self):
        with unittest.mock.patch.object(
            generate, "API_KEY_PATH", self.tmp / "no-such-key"
        ):
            code = generate.main(["--manifest", str(self.manifest_path), "--dry-run"])
        self.assertEqual(code, 1)

    def test_dry_run_fails_on_invalid_manifest(self):
        bad_manifest = self.tmp / "bad.json"
        write_json(bad_manifest, {"defaults": {}, "images": [{"id": "a"}]})
        with unittest.mock.patch.object(generate, "API_KEY_PATH", self.key_path):
            code = generate.main(["--manifest", str(bad_manifest), "--dry-run"])
        self.assertEqual(code, 1)


class MainGenerateTests(TempDirCase):
    def setUp(self):
        super().setUp()
        self.manifest_path = self.tmp / "manifest.json"
        write_json(
            self.manifest_path,
            {
                "defaults": {"style_suffix": "ink", "reference_image": None},
                "images": [
                    {"id": "a", "prompt": "a raven", "out": "out/a.png"},
                    {"id": "b", "prompt": "a skull", "out": "out/b.png"},
                ],
            },
        )
        self.key_path = self.tmp / "api-key"
        self.key_path.write_text("fake-key\n")

    def test_only_filters_to_single_image(self):
        with unittest.mock.patch.object(generate, "API_KEY_PATH", self.key_path):
            with unittest.mock.patch(
                "generate.call_gemini_api", return_value=b"PNGDATA"
            ) as mock_call:
                code = generate.main(
                    ["--manifest", str(self.manifest_path), "--only", "a"]
                )
        self.assertEqual(code, 0)
        mock_call.assert_called_once()
        self.assertTrue((self.tmp / "out" / "a.png").exists())
        self.assertFalse((self.tmp / "out" / "b.png").exists())

    def test_only_unknown_id_fails(self):
        with unittest.mock.patch.object(generate, "API_KEY_PATH", self.key_path):
            code = generate.main(
                ["--manifest", str(self.manifest_path), "--only", "nope"]
            )
        self.assertEqual(code, 1)

    def test_one_failure_does_not_stop_remaining_items(self):
        with unittest.mock.patch.object(generate, "API_KEY_PATH", self.key_path):
            with unittest.mock.patch(
                "generate.call_gemini_api",
                side_effect=[RuntimeError("boom"), b"PNGDATA"],
            ):
                code = generate.main(["--manifest", str(self.manifest_path)])
        self.assertEqual(code, 1)  # overall failure reported
        self.assertFalse((self.tmp / "out" / "a.png").exists())
        self.assertTrue((self.tmp / "out" / "b.png").exists())

    def test_api_key_never_printed(self):
        with unittest.mock.patch.object(generate, "API_KEY_PATH", self.key_path):
            with unittest.mock.patch(
                "generate.call_gemini_api", return_value=b"PNGDATA"
            ):
                out = io.StringIO()
                err = io.StringIO()
                with unittest.mock.patch("sys.stdout", out), unittest.mock.patch(
                    "sys.stderr", err
                ):
                    generate.main(["--manifest", str(self.manifest_path)])
        self.assertNotIn("fake-key", out.getvalue())
        self.assertNotIn("fake-key", err.getvalue())


if __name__ == "__main__":
    unittest.main()
