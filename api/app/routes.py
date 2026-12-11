from datetime import datetime, timezone
from . import aws
from fastapi import APIRouter, Depends, HTTPException, Query, status
from google.cloud.firestore_v1.base_query import FieldFilter

from .auth import User, get_current_user
from .db import user_col
from .models import Course, CourseIn, Plan, PlanIn, PlanUpdate

router = APIRouter()


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _not_found(what: str) -> HTTPException:
    return HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=f"{what} not found")


# ---------------- Courses ----------------
@router.get("/courses", response_model=list[Course])
def list_courses(user: User = Depends(get_current_user)):
    docs = user_col(user.oid, "courses").stream()
    items = [Course(id=d.id, **d.to_dict()) for d in docs]
    return sorted(items, key=lambda c: c.created_at)


@router.post("/courses", response_model=Course, status_code=status.HTTP_201_CREATED)
def create_course(body: CourseIn, user: User = Depends(get_current_user)):
    data = body.model_dump(mode="json") | {"created_at": _now()}
    ref = user_col(user.oid, "courses").document()
    ref.set(data)
    return Course(id=ref.id, **data)


@router.delete("/courses/{course_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_course(course_id: str, user: User = Depends(get_current_user)):
    ref = user_col(user.oid, "courses").document(course_id)
    if not ref.get().exists:
        raise _not_found("Course")

    by_course = FieldFilter("course_id", "==", course_id)

    # Plans of this course
    for plan in user_col(user.oid, "plans").where(filter=by_course).stream():
        plan.reference.delete()

    # Files of this course: S3 objects first, then the Firestore records
    files = list(user_col(user.oid, "files").where(filter=by_course).stream())
    keys: list[str] = []
    for f in files:
        data = f.to_dict()
        keys += [data.get("s3_key"), data.get("thumb_key")]
    aws.delete_objects(keys)
    for f in files:
        f.reference.delete()

    ref.delete()

# ---------------- Plans ----------------
@router.get("/plans", response_model=list[Plan])
def list_plans(
    course_id: str | None = Query(default=None),
    user: User = Depends(get_current_user),
):
    query = user_col(user.oid, "plans")
    if course_id:
        query = query.where(filter=FieldFilter("course_id", "==", course_id))
    items = [Plan(id=d.id, **d.to_dict()) for d in query.stream()]
    return sorted(items, key=lambda p: p.created_at)


@router.post("/plans", response_model=Plan, status_code=status.HTTP_201_CREATED)
def create_plan(body: PlanIn, user: User = Depends(get_current_user)):
    if not user_col(user.oid, "courses").document(body.course_id).get().exists:
        raise _not_found("Course")
    data = body.model_dump(mode="json") | {"done": False, "created_at": _now()}
    ref = user_col(user.oid, "plans").document()
    ref.set(data)
    return Plan(id=ref.id, **data)


@router.patch("/plans/{plan_id}", response_model=Plan)
def update_plan(plan_id: str, body: PlanUpdate, user: User = Depends(get_current_user)):
    ref = user_col(user.oid, "plans").document(plan_id)
    if not ref.get().exists:
        raise _not_found("Plan")
    ref.update({"done": body.done})
    return Plan(id=ref.id, **ref.get().to_dict())


@router.delete("/plans/{plan_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_plan(plan_id: str, user: User = Depends(get_current_user)):
    ref = user_col(user.oid, "plans").document(plan_id)
    if not ref.get().exists:
        raise _not_found("Plan")
    ref.delete()