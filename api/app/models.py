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