"""S3-triggered processor: creates thumbnails / extracts PDF metadata,
then notifies the API on Cloud Run with an HMAC-signed callback."""

import hashlib
import hmac
import io
import json
import os
import time
import urllib.parse
import urllib.request

import boto3
from PIL import Image, ImageOps
from pypdf import PdfReader

s3 = boto3.client("s3")
secrets = boto3.client("secretsmanager")

CALLBACK_URL = os.environ["CALLBACK_URL"]
HMAC_SECRET_ID = os.environ["HMAC_SECRET_ID"]
THUMB_SIZE = (320, 320)
MAX_BYTES = 10 * 1024 * 1024

_hmac_key: bytes | None = None


def _get_hmac_key() -> bytes:
    global _hmac_key
    if _hmac_key is None:
        value = secrets.get_secret_value(SecretId=HMAC_SECRET_ID)["SecretString"]
        _hmac_key = value.encode()
    return _hmac_key


def _send_callback(payload: dict) -> int:
    body = json.dumps(payload, separators=(",", ":")).encode()
    timestamp = str(int(time.time()))
    signature = hmac.new(
        _get_hmac_key(), timestamp.encode() + b"." + body, hashlib.sha256
    ).hexdigest()
    request = urllib.request.Request(
        CALLBACK_URL,
        data=body,
        method="POST",
        headers={
            "Content-Type": "application/json",
            "X-Timestamp": timestamp,
            "X-Signature": signature,
        },
    )
    with urllib.request.urlopen(request, timeout=10) as response:
        return response.status


def _make_thumbnail(data: bytes) -> tuple[bytes, int, int]:
    image = ImageOps.exif_transpose(Image.open(io.BytesIO(data)))
    width, height = image.size
    image.thumbnail(THUMB_SIZE)
    buffer = io.BytesIO()
    image.convert("RGB").save(buffer, "JPEG", quality=80)
    return buffer.getvalue(), width, height


def _process(bucket: str, key: str) -> None:
    # Expected key layout: uploads/{oid}/{file_id}/{filename}
    parts = key.split("/", 3)
    if len(parts) != 4 or parts[0] != "uploads":
        print(json.dumps({"skipped": key}))
        return
    _, oid, file_id, _filename = parts

    result: dict = {"oid": oid, "file_id": file_id, "status": "processed"}
    try:
        head = s3.head_object(Bucket=bucket, Key=key)
        size = head["ContentLength"]
        content_type = head.get("ContentType", "")
        result.update(size=size, content_type=content_type)

        if size > MAX_BYTES:
            raise ValueError("File is larger than 10 MB")

        data = s3.get_object(Bucket=bucket, Key=key)["Body"].read()

        if content_type.startswith("image/"):
            thumb, width, height = _make_thumbnail(data)
            thumb_key = f"thumbs/{oid}/{file_id}.jpg"
            s3.put_object(Bucket=bucket, Key=thumb_key, Body=thumb, ContentType="image/jpeg")
            result.update(thumb_key=thumb_key, width=width, height=height)
        elif content_type == "application/pdf":
            result["pages"] = len(PdfReader(io.BytesIO(data)).pages)
        else:
            raise ValueError(f"Unsupported content type: {content_type}")
    except Exception as exc:  # report failures to the API instead of crashing
        result.update(status="failed", error=str(exc)[:200])

    status = _send_callback(result)
    print(json.dumps({"key": key, "result": result, "callback_status": status}))


def handler(event, context):
    for record in event.get("Records", []):
        bucket = record["s3"]["bucket"]["name"]
        key = urllib.parse.unquote_plus(record["s3"]["object"]["key"])
        _process(bucket, key)