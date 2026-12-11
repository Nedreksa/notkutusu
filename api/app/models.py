from datetime import date, datetime

from pydantic import BaseModel, Field


class CourseIn(BaseModel):
    name: str = Field(min_length=1, max_length=100)
    code: str | None = Field(default=None, max_length=20)


class Course(CourseIn):
    id: str
    created_at: datetime


class PlanIn(BaseModel):
    course_id: str
    title: str = Field(min_length=1, max_length=200)
    due_date: date | None = None


class PlanUpdate(BaseModel):
    done: bool


class Plan(PlanIn):
    id: str
    done: bool = False
    created_at: datetime

class UploadRequest(BaseModel):
    course_id: str
    filename: str = Field(min_length=1, max_length=200)
    content_type: str
    size: int = Field(gt=0)


class FileItem(BaseModel):
    id: str
    course_id: str
    filename: str
    content_type: str
    size: int
    status: str  # pending | processed | failed
    s3_key: str
    thumb_key: str | None = None
    pages: int | None = None
    width: int | None = None
    height: int | None = None
    error: str | None = None
    created_at: datetime
    processed_at: datetime | None = None
    thumb_url: str | None = None
    download_url: str | None = None


class UploadResponse(BaseModel):
    file: FileItem
    upload_url: str
    required_headers: dict[str, str]


class ProcessedCallback(BaseModel):
    oid: str
    file_id: str
    status: str
    size: int | None = None
    content_type: str | None = None
    thumb_key: str | None = None
    pages: int | None = None
    width: int | None = None
    height: int | None = None
    error: str | None = None