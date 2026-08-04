#!/usr/bin/env python3
"""Gemini image generation pipeline for Sanity Toll art assets.

Reads a manifest JSON describing a batch of images to generate, calls the
Gemini `gemini-2.5-flash-image` model for each one, and writes the resulting
PNGs to the paths named in the manifest.

Standard library only (no requests, no third-party SDKs).

Usage:
    python3 generate.py --manifest manifest.json --dry-run
    python3 generate.py --manifest manifest.json [--only <id>]
"""

import argparse
import base64
import json
import sys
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


class ManifestError(ValueError):
    """Raised when the manifest JSON fails structural validation."""


def validate_manifest(data):
    """Validate manifest structure in place. Raises ManifestError on failure.

    Does not touch the filesystem or network — pure structural validation.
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

    return data


def load_manifest(path):
    """Load manifest JSON from disk and validate it.

    Raises json.JSONDecodeError on malformed JSON, ManifestError on
    structural problems, OSError if the file cannot be read.
    """
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    validate_manifest(data)
    return data


def build_prompt(item, defaults):
    """Compose the final prompt sent to the API: prompt + ' ' + style_suffix."""
    prompt = item["prompt"]
    style_suffix = (defaults or {}).get("style_suffix") or ""
    if style_suffix:
        return f"{prompt} {style_suffix}"
    return prompt


def resolve_out_path(item, manifest_path):
    """Resolve an image's 'out' path relative to the manifest's directory."""
    out = Path(item["out"])
    if out.is_absolute():
        return out
    return (Path(manifest_path).parent / out).resolve()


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


def _guess_mime_type(path):
    suffix = Path(path).suffix.lower()
    if suffix in (".jpg", ".jpeg"):
        return "image/jpeg"
    return "image/png"


def build_request_body(prompt, reference_image_path=None):
    """Build the generateContent request body, embedding a reference image
    (if given) as base64 inline_data alongside the text prompt."""
    parts = [{"text": prompt}]
    if reference_image_path:
        ref_path = Path(reference_image_path)
        with open(ref_path, "rb") as f:
            encoded = base64.b64encode(f.read()).decode("ascii")
        parts.append(
            {
                "inline_data": {
                    "mime_type": _guess_mime_type(ref_path),
                    "data": encoded,
                }
            }
        )
    return {"contents": [{"parts": parts}]}


def parse_response(response_json):
    """Extract base64-decoded image bytes from a generateContent response.

    Raises ValueError with a descriptive message when no image part is
    present (e.g. the model returned only text, or refused).
    """
    candidates = response_json.get("candidates") or []
    if not candidates:
        raise ValueError("response contained no candidates")

    content = candidates[0].get("content") or {}
    parts = content.get("parts") or []
    for part in parts:
        inline_data = part.get("inlineData") or part.get("inline_data")
        if inline_data and inline_data.get("data"):
            return base64.b64decode(inline_data["data"])

    raise ValueError("response contained no image data")


def call_gemini_api(prompt, api_key, reference_image_path=None):
    """Call the Gemini generateContent endpoint and return decoded image bytes.

    Retries once (total 2 attempts) on HTTP 429, with a short backoff.
    Any other HTTP error, or exhausting the retry budget, propagates.
    """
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
            with urllib.request.urlopen(request, timeout=120) as response:
                response_json = json.loads(response.read().decode("utf-8"))
            return parse_response(response_json)
        except urllib.error.HTTPError as e:
            if e.code == 429 and attempt <= MAX_RETRIES_ON_429:
                time.sleep(2 ** attempt)
                continue
            raise


def generate_one(item, defaults, manifest_path, api_key):
    """Generate a single image and write it to its resolved out path."""
    prompt = build_prompt(item, defaults)
    out_path = resolve_out_path(item, manifest_path)
    reference_image = defaults.get("reference_image")
    image_bytes = call_gemini_api(prompt, api_key, reference_image)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with open(out_path, "wb") as f:
        f.write(image_bytes)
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

    defaults = manifest["defaults"]
    images = _select_images(manifest["images"], args.only)
    if not images:
        print(f"no image with id '{args.only}' found in manifest", file=sys.stderr)
        return 1

    try:
        read_api_key()
    except (FileNotFoundError, ValueError) as e:
        print(f"api key error: {e}", file=sys.stderr)
        return 1

    if args.dry_run:
        print(f"manifest OK: {len(images)} image(s) to generate")
        for item in images:
            prompt = build_prompt(item, defaults)
            out_path = resolve_out_path(item, args.manifest)
            print(f"  [{item['id']}] -> {out_path}")
            print(f"      prompt: {prompt}")
        return 0

    api_key = read_api_key()

    had_error = False
    for item in images:
        try:
            prompt, out_path = generate_one(item, defaults, args.manifest, api_key)
            print(f"[{item['id']}] wrote {out_path}")
        except Exception as e:  # noqa: BLE001 - deliberately broad: continue batch
            had_error = True
            print(f"[{item['id']}] ERROR: {e}", file=sys.stderr)
            continue

    return 1 if had_error else 0


if __name__ == "__main__":
    sys.exit(main())
