import hashlib
import hmac
import re
import time
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request, Response, status
from google.cloud.firestore_v1.base_query import FieldFilter

from . import aws
from .auth import User, get_current_user
from .config import settings
from .db import user_col
from .models import FileItem, ProcessedCallback, UploadRequest, UploadResponse

router = APIRouter()

ALLOWED_TYPES = {"image/jpeg", "image/png", "image/webp", "application/pdf"}
MAX_BYTES = 10 * 1024 * 1024


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _safe_name(name: str) -> str:
    return re.sub(r"[^A-Za-z0-9._-]", "_", name)[-100:]


def _with_urls(item: FileItem) -> FileItem:
    if item.status == "processed":
        item.download_url = aws.presign_get(item.s3_key)
        if item.thumb_key:
            item.thumb_url = aws.presign_get(item.thumb_key)
    return item


@router.post("/files/upload-url", response_model=UploadResponse, status_code=status.HTTP_201_CREATED)
def create_upload_url(body: UploadRequest, user: User = Depends(get_current_user)):
    if body.content_type not in ALLOWED_TYPES:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Only JPEG, PNG, WEBP and PDF files are allowed")
    if body.size > MAX_BYTES:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "File is larger than 10 MB")
    if not user_col(user.oid, "courses").document(body.course_id).get().exists:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Course not found")

    ref = user_col(user.oid, "files").document()
    key = f"uploads/{user.oid}/{ref.id}/{_safe_name(body.filename)}"
    data = {
        "course_id": body.course_id,
        "filename": body.filename,
        "content_type": body.content_type,
        "size": body.size,
        "status": "pending",
        "s3_key": key,
        "created_at": _now(),
    }
    ref.set(data)
    return UploadResponse(
        file=FileItem(id=ref.id, **data),
        upload_url=aws.presign_put(key, body.content_type),
        required_headers={"Content-Type": body.content_type},
    )


@router.get("/files", response_model=list[FileItem])
def list_files(course_id: str | None = Query(default=None), user: User = Depends(get_current_user)):
    query = user_col(user.oid, "files")
    if course_id:
        query = query.where(filter=FieldFilter("course_id", "==", course_id))
    items = [_with_urls(FileItem(id=d.id, **d.to_dict())) for d in query.stream()]
    return sorted(items, key=lambda f: f.created_at, reverse=True)


@router.delete("/files/{file_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_file(file_id: str, user: User = Depends(get_current_user)):
    ref = user_col(user.oid, "files").document(file_id)
    snap = ref.get()
    if not snap.exists:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "File not found")
    doc = snap.to_dict()
    aws.delete_objects([doc.get("s3_key"), doc.get("thumb_key")])
    ref.delete()


# ---------- Internal callback from AWS Lambda (HMAC-signed) ----------
@router.post("/internal/files/processed", status_code=status.HTTP_204_NO_CONTENT, include_in_schema=False)
async def file_processed(
    request: Request,
    x_timestamp: str = Header(...),
    x_signature: str = Header(...),
):
    if not settings.callback_hmac:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "Callback not configured")

    body = await request.body()
    try:
        ts = int(x_timestamp)
    except ValueError:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Bad timestamp")
    if abs(time.time() - ts) > 300:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Stale request")

    expected = hmac.new(
        settings.callback_hmac.encode(), x_timestamp.encode() + b"." + body, hashlib.sha256
    ).hexdigest()
    if not hmac.compare_digest(expected, x_signature):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Bad signature")

    payload = ProcessedCallback.model_validate_json(body)
    ref = user_col(payload.oid, "files").document(payload.file_id)
    if not ref.get().exists:
        return Response(status_code=status.HTTP_204_NO_CONTENT)  # unknown file: ignore, no retry

    update = payload.model_dump(exclude_none=True, exclude={"oid", "file_id"})
    update["processed_at"] = _now()
    ref.update(update)