"""Unit tests for tools/imgen/generate.py.

Run with: python3 -m unittest discover tools/imgen

No test in this module makes a real network call. API interaction is
exercised via mocked generate._urlopen (the thin seam over the actual
socket) plus fixture JSON — never by mocking call_gemini_api itself, since
that is the one function that touches the API key and we want the real
header-building code to run under test.
"""

import base64
import binascii
import email.message
import io
import json
import shutil
import tempfile
import unittest
import unittest.mock
import urllib.error
import urllib.request
from pathlib import Path

import generate


def write_json(path, data):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f)


class TempDirCase(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)


class CapturedOutputCase(TempDirCase):
    """Base class that redirects stdout/stderr for the duration of each
    test, so individual tests don't need their own mock.patch("sys.stdout")
    boilerplate and test-runner output stays quiet."""

    def setUp(self):
        super().setUp()
        self._stdout_patcher = unittest.mock.patch("sys.stdout", io.StringIO())
        self._stderr_patcher = unittest.mock.patch("sys.stderr", io.StringIO())
        self.stdout = self._stdout_patcher.start()
        self.stderr = self._stderr_patcher.start()

    def tearDown(self):
        self._stdout_patcher.stop()
        self._stderr_patcher.stop()
        super().tearDown()


# --- Manifest structural validation -----------------------------------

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
        generate.validate_manifest(data, self.tmp)  # should not raise

    def test_missing_prompt_field_is_rejected(self):
        """Mutation guard: an image entry missing 'prompt' must fail validation."""
        data = self._valid_manifest()
        del data["images"][0]["prompt"]
        with self.assertRaises(generate.ManifestError):
            generate.validate_manifest(data, self.tmp)

    def test_missing_id_field_is_rejected(self):
        data = self._valid_manifest()
        del data["images"][0]["id"]
        with self.assertRaises(generate.ManifestError):
            generate.validate_manifest(data, self.tmp)

    def test_missing_out_field_is_rejected(self):
        data = self._valid_manifest()
        del data["images"][0]["out"]
        with self.assertRaises(generate.ManifestError):
            generate.validate_manifest(data, self.tmp)

    def test_empty_images_list_is_rejected(self):
        data = self._valid_manifest()
        data["images"] = []
        with self.assertRaises(generate.ManifestError):
            generate.validate_manifest(data, self.tmp)

    def test_missing_images_key_is_rejected(self):
        data = {"defaults": {}}
        with self.assertRaises(generate.ManifestError):
            generate.validate_manifest(data, self.tmp)

    def test_duplicate_ids_are_rejected(self):
        data = self._valid_manifest()
        data["images"][1]["id"] = "a"
        with self.assertRaises(generate.ManifestError):
            generate.validate_manifest(data, self.tmp)

    def test_non_dict_root_is_rejected(self):
        with self.assertRaises(generate.ManifestError):
            generate.validate_manifest(["not", "a", "dict"], self.tmp)

    def test_reference_image_that_does_not_exist_is_rejected(self):
        data = self._valid_manifest()
        data["defaults"]["reference_image"] = "refs/missing.png"
        with self.assertRaises(generate.ManifestError):
            generate.validate_manifest(data, self.tmp)

    def test_reference_image_that_exists_and_is_valid_png_passes(self):
        ref_dir = self.tmp / "refs"
        ref_dir.mkdir()
        (ref_dir / "style.png").write_bytes(generate.PNG_MAGIC + b"REF")
        data = self._valid_manifest()
        data["defaults"]["reference_image"] = "refs/style.png"
        generate.validate_manifest(data, self.tmp)  # should not raise


# --- Path containment: the manifest is untrusted input ------------------

class PathContainmentTests(CapturedOutputCase):
    def setUp(self):
        super().setUp()
        self.key_path = self.tmp / "api-key"
        self.key_path.write_text("fake-key\n")

    def _write_manifest_with_out(self, out_value):
        manifest_path = self.tmp / "manifest.json"
        write_json(
            manifest_path,
            {
                "defaults": {"style_suffix": "ink", "reference_image": None},
                "images": [{"id": "a", "prompt": "a raven", "out": out_value}],
            },
        )
        return manifest_path

    def test_relative_traversal_out_is_rejected(self):
        manifest_path = self._write_manifest_with_out("../../x.png")
        with self.assertRaises(generate.ManifestError):
            generate.load_manifest(manifest_path)

    def test_absolute_out_is_rejected(self):
        manifest_path = self._write_manifest_with_out("/etc/x.png")
        with self.assertRaises(generate.ManifestError):
            generate.load_manifest(manifest_path)

    def test_nested_traversal_out_is_rejected(self):
        manifest_path = self._write_manifest_with_out("out/../../../x.png")
        with self.assertRaises(generate.ManifestError):
            generate.load_manifest(manifest_path)

    def test_dry_run_rejects_traversal_out_nonzero_exit_and_message(self):
        """Acceptance criterion 2(a): dry-run on a manifest with a
        traversal 'out' must exit non-zero and say why."""
        manifest_path = self._write_manifest_with_out("../../x.png")
        with unittest.mock.patch.object(generate, "API_KEY_PATH", self.key_path):
            code = generate.main(["--manifest", str(manifest_path), "--dry-run"])
        self.assertEqual(code, 1)
        self.assertIn("escapes manifest directory", self.stderr.getvalue())

    def test_reference_image_traversal_is_rejected(self):
        manifest_path = self.tmp / "manifest.json"
        write_json(
            manifest_path,
            {
                "defaults": {
                    "style_suffix": "ink",
                    "reference_image": "../../outside.png",
                },
                "images": [{"id": "a", "prompt": "a raven", "out": "out/a.png"}],
            },
        )
        with self.assertRaises(generate.ManifestError):
            generate.load_manifest(manifest_path)

    def test_reference_image_absolute_path_is_rejected(self):
        manifest_path = self.tmp / "manifest.json"
        write_json(
            manifest_path,
            {
                "defaults": {"style_suffix": "ink", "reference_image": "/etc/passwd"},
                "images": [{"id": "a", "prompt": "a raven", "out": "out/a.png"}],
            },
        )
        with self.assertRaises(generate.ManifestError):
            generate.load_manifest(manifest_path)

    def test_valid_relative_out_within_manifest_dir_is_accepted(self):
        manifest_path = self._write_manifest_with_out("nested/deep/a.png")
        data = generate.load_manifest(manifest_path)  # should not raise
        self.assertEqual(len(data["images"]), 1)


class ResolveWithinTests(TempDirCase):
    def test_resolve_out_path_relative_to_manifest_dir(self):
        item = {"id": "a", "out": "out/a.png"}
        result = generate.resolve_out_path(item, self.tmp)
        self.assertEqual(result, (self.tmp / "out" / "a.png").resolve())

    def test_resolve_out_path_absolute_raises(self):
        item = {"id": "a", "out": "/tmp/absolute/a.png"}
        with self.assertRaises(generate.ManifestError):
            generate.resolve_out_path(item, self.tmp)

    def test_resolve_out_path_traversal_raises(self):
        item = {"id": "a", "out": "../escape.png"}
        with self.assertRaises(generate.ManifestError):
            generate.resolve_out_path(item, self.tmp)

    def test_resolve_input_path_relative_to_manifest_dir(self):
        result = generate.resolve_input_path("refs/style.png", self.tmp)
        self.assertEqual(result, (self.tmp / "refs" / "style.png").resolve())

    def test_resolve_input_path_absolute_raises(self):
        with self.assertRaises(generate.ManifestError):
            generate.resolve_input_path("/etc/passwd", self.tmp)

    def test_resolve_input_path_traversal_raises(self):
        with self.assertRaises(generate.ManifestError):
            generate.resolve_input_path("../../escape.png", self.tmp)


# --- load_manifest (end-to-end through the public entrypoint) -----------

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
            {"defaults": {}, "images": [{"id": "a", "out": "out/a.png"}]},
        )
        with self.assertRaises(generate.ManifestError):
            generate.load_manifest(manifest_path)

    def test_load_manifest_bad_json_raises(self):
        manifest_path = self.tmp / "manifest.json"
        with open(manifest_path, "w") as f:
            f.write("{not valid json")
        with self.assertRaises(json.JSONDecodeError):
            generate.load_manifest(manifest_path)


# --- Prompt composition ---------------------------------------------------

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


# --- API key handling ------------------------------------------------------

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


# --- Reference image content validation (magic bytes, size cap) ---------

class ValidateReferenceImageTests(TempDirCase):
    def test_missing_file_raises(self):
        with self.assertRaises(generate.ManifestError):
            generate.validate_reference_image(self.tmp / "nope.png")

    def test_valid_png_returns_mime_type(self):
        path = self.tmp / "ref.png"
        path.write_bytes(generate.PNG_MAGIC + b"REST")
        self.assertEqual(generate.validate_reference_image(path), "image/png")

    def test_valid_jpeg_returns_mime_type(self):
        path = self.tmp / "ref.jpg"
        path.write_bytes(generate.JPEG_MAGIC + b"\xe0REST")
        self.assertEqual(generate.validate_reference_image(path), "image/jpeg")

    def test_png_extension_with_wrong_content_is_rejected(self):
        """Extension lies; magic bytes must be checked, not just the suffix."""
        path = self.tmp / "ref.png"
        path.write_bytes(b"not actually a png")
        with self.assertRaises(generate.ManifestError):
            generate.validate_reference_image(path)

    def test_oversized_file_is_rejected(self):
        path = self.tmp / "big.png"
        path.write_bytes(generate.PNG_MAGIC + b"\x00" * 100)
        with unittest.mock.patch.object(generate, "MAX_REFERENCE_IMAGE_BYTES", 10):
            with self.assertRaises(generate.ManifestError):
                generate.validate_reference_image(path)


# --- Request body construction --------------------------------------------

class BuildRequestBodyTests(TempDirCase):
    def test_text_only_request(self):
        body = generate.build_request_body("a raven")
        self.assertEqual(body, {"contents": [{"parts": [{"text": "a raven"}]}]})

    def test_request_with_png_reference_image_embeds_base64(self):
        ref_path = self.tmp / "ref.png"
        raw_bytes = generate.PNG_MAGIC + b"FAKE"
        ref_path.write_bytes(raw_bytes)

        body = generate.build_request_body("a raven", reference_image_path=ref_path)

        parts = body["contents"][0]["parts"]
        self.assertEqual(parts[0], {"text": "a raven"})
        self.assertEqual(parts[1]["inline_data"]["mime_type"], "image/png")
        decoded = base64.b64decode(parts[1]["inline_data"]["data"])
        self.assertEqual(decoded, raw_bytes)

    def test_request_with_jpeg_reference_image_embeds_base64(self):
        ref_path = self.tmp / "ref.jpg"
        raw_bytes = generate.JPEG_MAGIC + b"\xe0FAKEJPEG"
        ref_path.write_bytes(raw_bytes)

        body = generate.build_request_body("a raven", reference_image_path=ref_path)

        parts = body["contents"][0]["parts"]
        self.assertEqual(parts[1]["inline_data"]["mime_type"], "image/jpeg")
        decoded = base64.b64decode(parts[1]["inline_data"]["data"])
        self.assertEqual(decoded, raw_bytes)

    def test_rejects_reference_image_with_bad_magic_bytes(self):
        ref_path = self.tmp / "ref.png"  # extension lies about content
        ref_path.write_bytes(b"definitely not an image")
        with self.assertRaises(generate.ManifestError):
            generate.build_request_body("a raven", reference_image_path=ref_path)

    def test_rejects_oversized_reference_image(self):
        ref_path = self.tmp / "big.png"
        ref_path.write_bytes(generate.PNG_MAGIC + b"\x00" * 100)
        with unittest.mock.patch.object(generate, "MAX_REFERENCE_IMAGE_BYTES", 10):
            with self.assertRaises(generate.ManifestError):
                generate.build_request_body("a raven", reference_image_path=ref_path)


# --- Response parsing -------------------------------------------------------

class ParseResponseTests(unittest.TestCase):
    def _fixture_response(self, b64_data, key="inlineData"):
        return {
            "candidates": [
                {
                    "content": {
                        "parts": [{key: {"mimeType": "image/png", "data": b64_data}}],
                        "role": "model",
                    }
                }
            ]
        }

    def test_extracts_image_bytes_camel_case(self):
        raw = b"\x89PNG\r\n\x1a\nSOMEDATA"
        encoded = base64.b64encode(raw).decode("ascii")
        response = self._fixture_response(encoded, key="inlineData")
        self.assertEqual(generate.parse_response(response), raw)

    def test_extracts_image_bytes_snake_case(self):
        """Gemini's REST API commonly accepts snake_case on input; guard
        that we also handle it if it ever appears on a response."""
        raw = b"\x89PNG\r\n\x1a\nSOMEDATA"
        encoded = base64.b64encode(raw).decode("ascii")
        response = self._fixture_response(encoded, key="inline_data")
        self.assertEqual(generate.parse_response(response), raw)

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

    def test_invalid_base64_raises(self):
        response = self._fixture_response("not-valid-base64!!", key="inlineData")
        with self.assertRaises(binascii.Error):
            generate.parse_response(response)


# --- Network layer: retries, no-key-in-url, redirect refusal -------------

class CallGeminiApiTests(unittest.TestCase):
    def _fake_response(self, payload_dict):
        fake_resp = unittest.mock.MagicMock()
        fake_resp.read.return_value = json.dumps(payload_dict).encode("utf-8")
        fake_resp.__enter__.return_value = fake_resp
        fake_resp.__exit__.return_value = False
        return fake_resp

    def _png_payload(self, raw=b"PNGDATA"):
        encoded = base64.b64encode(raw).decode("ascii")
        return {"candidates": [{"content": {"parts": [{"inlineData": {"data": encoded}}]}}]}, raw

    def test_success_returns_bytes(self):
        payload, raw = self._png_payload()
        fake_resp = self._fake_response(payload)

        with unittest.mock.patch(
            "generate._urlopen", return_value=fake_resp
        ) as mock_urlopen:
            result = generate.call_gemini_api("a raven", "fake-key")

        self.assertEqual(result, raw)
        mock_urlopen.assert_called_once()
        sent_request = mock_urlopen.call_args[0][0]
        self.assertEqual(sent_request.get_header("X-goog-api-key"), "fake-key")
        self.assertNotIn("fake-key", sent_request.full_url)

    def test_retries_once_on_429_then_succeeds(self):
        payload, raw = self._png_payload()
        fake_resp = self._fake_response(payload)
        http_error = urllib.error.HTTPError(
            url="x", code=429, msg="rate limited", hdrs=None, fp=None
        )

        with unittest.mock.patch(
            "generate._urlopen", side_effect=[http_error, fake_resp]
        ) as mock_urlopen, unittest.mock.patch("generate.time.sleep"):
            result = generate.call_gemini_api("a raven", "fake-key")

        self.assertEqual(result, raw)
        self.assertEqual(mock_urlopen.call_count, 2)

    def test_raises_after_exceeding_retry_budget(self):
        http_error = urllib.error.HTTPError(
            url="x", code=429, msg="rate limited", hdrs=None, fp=None
        )
        with unittest.mock.patch(
            "generate._urlopen", side_effect=[http_error, http_error]
        ), unittest.mock.patch("generate.time.sleep"):
            with self.assertRaises(urllib.error.HTTPError):
                generate.call_gemini_api("a raven", "fake-key")

    def test_non_429_http_error_is_not_retried(self):
        http_error = urllib.error.HTTPError(
            url="x", code=500, msg="server error", hdrs=None, fp=None
        )
        with unittest.mock.patch(
            "generate._urlopen", side_effect=[http_error]
        ) as mock_urlopen:
            with self.assertRaises(urllib.error.HTTPError):
                generate.call_gemini_api("a raven", "fake-key")
        mock_urlopen.assert_called_once()


class NoRedirectHandlerTests(unittest.TestCase):
    def test_redirect_is_refused(self):
        """A misbehaving/compromised endpoint that tries to redirect us
        elsewhere must not have our x-goog-api-key header replayed to it."""
        handler = generate._NoRedirectHandler()
        req = urllib.request.Request(generate.API_URL)
        with self.assertRaises(urllib.error.HTTPError):
            handler.redirect_request(
                req, None, 302, "Found", {}, "https://evil.example.com/steal"
            )


# --- Atomic write ------------------------------------------------------

class AtomicWriteTests(TempDirCase):
    def test_writes_file_and_leaves_no_temp_file_behind(self):
        out_path = self.tmp / "sub" / "a.png"
        generate._atomic_write(out_path, b"PNGDATA")
        self.assertEqual(out_path.read_bytes(), b"PNGDATA")
        leftovers = list((self.tmp / "sub").glob(".*"))
        self.assertEqual(leftovers, [])


# --- CLI: --dry-run ----------------------------------------------------

class MainDryRunTests(CapturedOutputCase):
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
                code = generate.main(
                    ["--manifest", str(self.manifest_path), "--dry-run"]
                )
        self.assertEqual(code, 0)
        mock_call.assert_not_called()

        output = self.stdout.getvalue()
        expected_a = (self.tmp / "out" / "a.png").resolve()
        expected_b = (self.tmp / "out" / "b.png").resolve()
        self.assertIn("manifest OK: 2 image(s) to generate", output)
        self.assertIn(f"[a] -> {expected_a}", output)
        self.assertIn(f"[b] -> {expected_b}", output)
        self.assertIn("prompt: a raven dark ink etching", output)
        self.assertIn("prompt: a skull dark ink etching", output)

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


# --- CLI: real generation path (call_gemini_api mocked) ------------------

class MainGenerateTests(CapturedOutputCase):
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
                "generate.call_gemini_api",
                return_value=generate.PNG_MAGIC + b"DATA",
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
                side_effect=[RuntimeError("boom"), generate.PNG_MAGIC + b"DATA"],
            ):
                code = generate.main(["--manifest", str(self.manifest_path)])
        self.assertEqual(code, 1)  # overall failure reported
        self.assertFalse((self.tmp / "out" / "a.png").exists())
        self.assertTrue((self.tmp / "out" / "b.png").exists())

    def test_non_png_api_response_is_rejected(self):
        with unittest.mock.patch.object(generate, "API_KEY_PATH", self.key_path):
            with unittest.mock.patch(
                "generate.call_gemini_api", return_value=b"not a png"
            ):
                code = generate.main(
                    ["--manifest", str(self.manifest_path), "--only", "a"]
                )
        self.assertEqual(code, 1)
        self.assertIn("not a valid PNG", self.stderr.getvalue())
        self.assertFalse((self.tmp / "out" / "a.png").exists())


# --- Coverage gap fix: style_suffix + reference_image must reach the API call

class MainGenerateWiringTests(CapturedOutputCase):
    """Closes the coverage hole flagged in code review: nothing previously
    asserted that build_prompt's style_suffix concatenation, or a resolved
    reference_image, actually reach call_gemini_api. Mutation guard: if the
    style_suffix concatenation is removed from build_prompt, or
    generate_one hardcodes reference_image_path=None, this test goes red.
    """

    def setUp(self):
        super().setUp()
        ref_dir = self.tmp / "refs"
        ref_dir.mkdir()
        self.ref_path = ref_dir / "style.png"
        self.ref_path.write_bytes(generate.PNG_MAGIC + b"REF")

        self.manifest_path = self.tmp / "manifest.json"
        write_json(
            self.manifest_path,
            {
                "defaults": {
                    "style_suffix": "dark ink etching, single accent red",
                    "reference_image": "refs/style.png",
                },
                "images": [{"id": "a", "prompt": "a raven", "out": "out/a.png"}],
            },
        )
        self.key_path = self.tmp / "api-key"
        self.key_path.write_text("fake-key\n")

    def test_style_suffix_and_reference_image_reach_the_api_call(self):
        with unittest.mock.patch.object(generate, "API_KEY_PATH", self.key_path):
            with unittest.mock.patch(
                "generate.call_gemini_api",
                return_value=generate.PNG_MAGIC + b"OUT",
            ) as mock_call:
                code = generate.main(["--manifest", str(self.manifest_path)])

        self.assertEqual(code, 0)
        mock_call.assert_called_once()
        called_prompt, called_key, called_ref = mock_call.call_args[0]

        self.assertTrue(
            called_prompt.endswith("dark ink etching, single accent red"),
            f"prompt did not carry the style_suffix: {called_prompt!r}",
        )
        self.assertEqual(called_key, "fake-key")
        self.assertEqual(
            Path(called_ref).resolve(),
            self.ref_path.resolve(),
            "reference_image passed to the API must be resolved relative "
            "to the manifest directory, not the CWD",
        )


# --- Coverage gap fix: prove the key never leaks through a real error path

class ApiKeyNeverLeakedTests(CapturedOutputCase):
    """Replaces the old fake-guard test that mocked out call_gemini_api
    entirely (so it never touched the code that actually builds headers
    with the key). Here only the transport (_urlopen) is mocked; the real
    request-building / error-handling code runs. The mocked HTTPError
    carries a header that echoes the key back — simulating a
    misconfigured upstream that reflects request headers into an error —
    so that if error handling ever starts dumping raw exception internals
    (e.g. `print(e.hdrs)`), this test catches the leak.
    """

    def setUp(self):
        super().setUp()
        self.manifest_path = self.tmp / "manifest.json"
        write_json(
            self.manifest_path,
            {
                "defaults": {"style_suffix": "ink", "reference_image": None},
                "images": [{"id": "a", "prompt": "a raven", "out": "out/a.png"}],
            },
        )
        self.key_path = self.tmp / "api-key"
        self.key_path.write_text("fake-key\n")

    def _http_error_echoing_key(self):
        hdrs = email.message.Message()
        hdrs["X-Echoed-Request-Headers"] = "x-goog-api-key: fake-key"
        return urllib.error.HTTPError(
            url=generate.API_URL, code=500, msg="server error", hdrs=hdrs, fp=None
        )

    def test_key_never_leaks_through_real_request_and_error_path(self):
        with unittest.mock.patch.object(generate, "API_KEY_PATH", self.key_path):
            with unittest.mock.patch(
                "generate._urlopen", side_effect=self._http_error_echoing_key()
            ):
                code = generate.main(["--manifest", str(self.manifest_path)])

        self.assertEqual(code, 1)
        self.assertNotIn("fake-key", self.stdout.getvalue())
        self.assertNotIn("fake-key", self.stderr.getvalue())


if __name__ == "__main__":
    unittest.main()
