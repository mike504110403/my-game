#!/usr/bin/env python3
"""Gemini image generation pipeline for Sanity Toll art assets.

Reads a manifest JSON describing a batch of images to generate, calls the
Gemini `gemini-2.5-flash-image` model for each one, and writes the resulting
PNGs to the paths named in the manifest.

The manifest is untrusted input: every path field it names ('out',
'reference_image') is resolved relative to the manifest's own directory and
checked for containment before anything touches disk or network. See
_resolve_within, the single place this rule is enforced.

Standard library only (no requests, no third-party SDKs).

Usage:
    python3 generate.py --manifest manifest.json --dry-run
    python3 generate.py --manifest manifest.json [--only <id>]
"""

import argparse
import base64
import json
import os
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

API_KEY_PATH = Path.home() / ".config" / "gemini" / "api-key"
API_URL = (
    "https://generativelanguage.googleapis.com/v1beta/models/"
    "gemini-2.5-flash-image:generateContent"
)
MAX_RETRIES_ON_429 = 1
REQUIRED_IMAGE_FIELDS = ("id", "prompt", "out")

PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
JPEG_MAGIC = b"\xff\xd8\xff"
MAX_REFERENCE_IMAGE_BYTES = 20 * 1024 * 1024  # 20MB cap on reference images


class ManifestError(ValueError):
    """Raised when the manifest JSON, or a path/file it references, fails
    validation. The manifest is treated as untrusted input."""


# --- Path safety -------------------------------------------------------
#
# Every path field the manifest names is resolved relative to the
# manifest's own directory and MUST stay within it: no absolute paths, no
# '..' escapes. Enforced once, here, and reused by both 'out' and
# 'reference_image' so there is exactly one containment rule in the file.

def _resolve_within(raw, base_dir, label):
    """Resolve `raw` relative to `base_dir`; reject absolute paths and any
    result that escapes `base_dir`. Raises ManifestError otherwise."""
    if not raw:
        raise ManifestError(f"{label} must not be empty")
    raw_path = Path(raw)
    if raw_path.is_absolute():
        raise ManifestError(
            f"{label} must be a path relative to the manifest's directory, "
            f"got absolute path: {raw}"
        )
    base_dir = Path(base_dir).resolve()
    candidate = (base_dir / raw_path).resolve()
    try:
        candidate.relative_to(base_dir)
    except ValueError:
        raise ManifestError(
            f"{label} '{raw}' escapes manifest directory {base_dir}: {candidate}"
        )
    return candidate


def resolve_out_path(item, manifest_dir):
    """Resolve an image's 'out' path relative to manifest_dir, rejecting
    absolute paths and any path that escapes that directory."""
    label = f"images[id={item.get('id')!r}].out"
    return _resolve_within(item["out"], manifest_dir, label)


def resolve_input_path(raw, manifest_dir):
    """Resolve an input path (e.g. reference_image) relative to
    manifest_dir, under the same containment rule as resolve_out_path."""
    return _resolve_within(raw, manifest_dir, "reference_image")


# --- Reference image validation -----------------------------------------

def _detect_image_mime_type(header_bytes):
    if header_bytes.startswith(PNG_MAGIC):
        return "image/png"
    if header_bytes.startswith(JPEG_MAGIC):
        return "image/jpeg"
    return None


def validate_reference_image(path):
    """Validate a resolved reference-image path: must exist, be under the
    size cap, and be a real PNG/JPEG by magic bytes — never trust the file
    extension alone. Returns the detected mime type; raises ManifestError
    otherwise."""
    path = Path(path)
    if not path.exists():
        raise ManifestError(f"reference_image not found: {path}")
    size = path.stat().st_size
    if size > MAX_REFERENCE_IMAGE_BYTES:
        raise ManifestError(
            f"reference_image exceeds {MAX_REFERENCE_IMAGE_BYTES}-byte cap "
            f"({size} bytes): {path}"
        )
    with open(path, "rb") as f:
        header = f.read(8)
    mime_type = _detect_image_mime_type(header)
    if mime_type is None:
        raise ManifestError(
            f"reference_image is not a recognized PNG/JPEG file "
            f"(bad magic bytes): {path}"
        )
    return mime_type


# --- Manifest ------------------------------------------------------------

def validate_manifest(data, manifest_dir):
    """Validate manifest structure and every path it names. Mutates `data`
    in place to fill in default values (style_suffix, reference_image) —
    this function returns nothing; callers keep using their own `data`
    reference (see load_manifest). Pick one semantic and stick to it: this
    is an in-place validator/normalizer, not a constructor.

    Raises ManifestError on any structural or path-containment problem, so
    --dry-run surfaces every problem before any API call is made.
    """
    if not isinstance(data, dict):
        raise ManifestError("manifest root must be a JSON object")

    if "images" not in data or not isinstance(data["images"], list):
        raise ManifestError("manifest must contain an 'images' list")
    if not data["images"]:
        raise ManifestError("'images' list must not be empty")

    defaults = data.get("defaults", {})
    if not isinstance(defaults, dict):
        raise ManifestError("'defaults' must be a JSON object")
    defaults.setdefault("style_suffix", "")
    defaults.setdefault("reference_image", None)
    data["defaults"] = defaults

    if defaults["reference_image"]:
        ref_path = resolve_input_path(defaults["reference_image"], manifest_dir)
        validate_reference_image(ref_path)

    seen_ids = set()
    for idx, item in enumerate(data["images"]):
        if not isinstance(item, dict):
            raise ManifestError(f"images[{idx}] must be a JSON object")
        for field in REQUIRED_IMAGE_FIELDS:
            if not item.get(field):
                raise ManifestError(
                    f"images[{idx}] missing required field '{field}'"
                )
        if item["id"] in seen_ids:
            raise ManifestError(f"duplicate image id '{item['id']}'")
        seen_ids.add(item["id"])
        resolve_out_path(item, manifest_dir)  # raises ManifestError if it escapes


def load_manifest(path):
    """Load manifest JSON from disk and validate it (structure + path
    containment). Raises json.JSONDecodeError on malformed JSON,
    ManifestError on structural/path problems, OSError if unreadable."""
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    manifest_dir = Path(path).resolve().parent
    validate_manifest(data, manifest_dir)
    return data


def build_prompt(item, defaults):
    """Compose the final prompt sent to the API: prompt + ' ' + style_suffix."""
    prompt = item["prompt"]
    style_suffix = (defaults or {}).get("style_suffix") or ""
    if style_suffix:
        return f"{prompt} {style_suffix}"
    return prompt


def read_api_key(path=None):
    """Read and strip the Gemini API key from disk. Never logs the key itself."""
    key_path = Path(path) if path is not None else API_KEY_PATH
    if not key_path.exists():
        raise FileNotFoundError(f"API key file not found: {key_path}")
    with open(key_path, "r", encoding="utf-8") as f:
        key = f.read().strip()
    if not key:
        raise ValueError(f"API key file is empty: {key_path}")
    return key


def build_request_body(prompt, reference_image_path=None):
    """Build the generateContent request body. If a reference image path is
    given, it is validated (exists, size cap, real PNG/JPEG by magic bytes)
    and embedded as base64 inline_data alongside the text prompt."""
    parts = [{"text": prompt}]
    if reference_image_path:
        ref_path = Path(reference_image_path)
        mime_type = validate_reference_image(ref_path)
        with open(ref_path, "rb") as f:
            raw_bytes = f.read()
        encoded = base64.b64encode(raw_bytes).decode("ascii")
        parts.append(
            {"inline_data": {"mime_type": mime_type, "data": encoded}}
        )
    return {"contents": [{"parts": parts}]}


def parse_response(response_json):
    """Extract base64-decoded image bytes from a generateContent response.

    Raises ValueError when no image part is present (e.g. the model
    returned only text, or refused). base64.b64decode(validate=True) raises
    binascii.Error on malformed base64.
    """
    candidates = response_json.get("candidates") or []
    if not candidates:
        raise ValueError("response contained no candidates")

    content = candidates[0].get("content") or {}
    parts = content.get("parts") or []
    for part in parts:
        inline_data = part.get("inlineData") or part.get("inline_data")
        if inline_data and inline_data.get("data"):
            return base64.b64decode(inline_data["data"], validate=True)

    raise ValueError("response contained no image data")


# --- Network ---------------------------------------------------------------

class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    """Refuses HTTP redirects. urllib normally replays request headers
    (including our x-goog-api-key) to whatever host a redirect points at;
    the Gemini API has no legitimate reason to redirect this call, so any
    redirect is treated as suspicious and rejected outright rather than
    silently followed."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise urllib.error.HTTPError(
            newurl,
            code,
            "refusing to follow redirect away from the API host",
            headers,
            fp,
        )


_OPENER = urllib.request.build_opener(_NoRedirectHandler)


def _urlopen(request, timeout):
    """Thin, patchable seam over the opener — the only function in this
    module that actually touches the network. Tests patch this, never the
    higher-level call_gemini_api, so the real request-building/header code
    is always exercised."""
    return _OPENER.open(request, timeout=timeout)


def call_gemini_api(prompt, api_key, reference_image_path=None):
    """Call the Gemini generateContent endpoint and return decoded image bytes.

    Retries once (total 2 attempts) on HTTP 429, with a short backoff. Any
    other HTTP error, or exhausting the retry budget, propagates."""
    body = build_request_body(prompt, reference_image_path)
    payload = json.dumps(body).encode("utf-8")

    attempt = 0
    while True:
        attempt += 1
        request = urllib.request.Request(
            API_URL,
            data=payload,
            headers={
                "Content-Type": "application/json",
                "x-goog-api-key": api_key,
            },
            method="POST",
        )
        try:
            with _urlopen(request, timeout=120) as response:
                response_json = json.loads(response.read().decode("utf-8"))
            return parse_response(response_json)
        except urllib.error.HTTPError as e:
            if e.code == 429 and attempt <= MAX_RETRIES_ON_429:
                time.sleep(2 ** attempt)
                continue
            raise


# --- Writing output ----------------------------------------------------

def _atomic_write(path, data):
    """Write `data` to `path` atomically via a temp file + os.replace, so a
    crash mid-write never leaves a corrupt/partial file at the destination."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(
        dir=str(path.parent), prefix=f".{path.name}.", suffix=".tmp"
    )
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        os.replace(tmp_name, path)
    except BaseException:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def generate_one(item, defaults, manifest_dir, api_key):
    """Generate a single image and write it to its resolved out path."""
    prompt = build_prompt(item, defaults)
    out_path = resolve_out_path(item, manifest_dir)

    reference_image = defaults.get("reference_image")
    reference_image_path = (
        resolve_input_path(reference_image, manifest_dir)
        if reference_image
        else None
    )

    image_bytes = call_gemini_api(prompt, api_key, reference_image_path)
    if not image_bytes.startswith(PNG_MAGIC):
        raise ValueError("API response is not a valid PNG (bad magic bytes)")

    _atomic_write(out_path, image_bytes)
    return prompt, out_path


def _select_images(images, only_id):
    if only_id is None:
        return images
    return [item for item in images if item["id"] == only_id]


def main(argv=None):
    parser = argparse.ArgumentParser(description="Gemini image generation pipeline")
    parser.add_argument("--manifest", required=True, help="Path to manifest JSON")
    parser.add_argument("--only", default=None, help="Only generate the image with this id")
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Validate manifest and key, list images, do not call the API",
    )
    args = parser.parse_args(argv)

    try:
        manifest = load_manifest(args.manifest)
    except (ManifestError, OSError, json.JSONDecodeError) as e:
        print(f"manifest error: {e}", file=sys.stderr)
        return 1

    manifest_dir = Path(args.manifest).resolve().parent
    defaults = manifest["defaults"]
    images = _select_images(manifest["images"], args.only)
    if not images:
        print(f"no image with id '{args.only}' found in manifest", file=sys.stderr)
        return 1

    try:
        api_key = read_api_key()  # called exactly once, whether dry-run or not
    except (FileNotFoundError, ValueError) as e:
        print(f"api key error: {e}", file=sys.stderr)
        return 1

    if args.dry_run:
        print(f"manifest OK: {len(images)} image(s) to generate")
        for item in images:
            prompt = build_prompt(item, defaults)
            out_path = resolve_out_path(item, manifest_dir)
            print(f"  [{item['id']}] -> {out_path}")
            print(f"      prompt: {prompt}")
        return 0

    had_error = False
    for item in images:
        try:
            prompt, out_path = generate_one(item, defaults, manifest_dir, api_key)
            print(f"[{item['id']}] wrote {out_path}")
        except Exception as e:  # noqa: BLE001 - deliberately broad: continue batch
            had_error = True
            print(f"[{item['id']}] ERROR: {e}", file=sys.stderr)
            continue

    return 1 if had_error else 0


if __name__ == "__main__":
    sys.exit(main())
