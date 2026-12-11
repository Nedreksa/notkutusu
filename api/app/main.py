from fastapi import Depends, FastAPI
from fastapi.middleware.cors import CORSMiddleware

from .auth import User, get_current_user
from .config import settings
from .files import router as files_router
from .routes import router

app = FastAPI(title="NotKutusu API", version="0.2.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.allowed_origins,
    allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type"],
)


@app.get("/health")
def health() -> dict:
    return {"status": "ok"}


@app.get("/me")
def me(user: User = Depends(get_current_user)) -> User:
    return user


app.include_router(router)
app.include_router(files_router)