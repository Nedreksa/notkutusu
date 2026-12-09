import jwt
from jwt import PyJWKClient
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel

from .config import settings

_bearer = HTTPBearer(auto_error=False)
_jwks = PyJWKClient(settings.jwks_url, cache_keys=True, lifespan=3600)


class User(BaseModel):
    oid: str
    name: str | None = None
    email: str | None = None


def _unauthorized(detail: str) -> HTTPException:
    return HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail=detail,
        headers={"WWW-Authenticate": "Bearer"},
    )


def get_current_user(
    creds: HTTPAuthorizationCredentials | None = Depends(_bearer),
) -> User:
    if creds is None:
        raise _unauthorized("Missing bearer token")

    token = creds.credentials
    try:
        signing_key = _jwks.get_signing_key_from_jwt(token).key
        claims = jwt.decode(
            token,
            signing_key,
            algorithms=["RS256"],
            audience=settings.api_client_id,
            issuer=settings.issuer,
            options={"require": ["exp", "iat", "aud", "iss", "oid"]},
        )
    except jwt.PyJWTError as exc:
        raise _unauthorized(f"Invalid token: {exc.__class__.__name__}")

    scopes = claims.get("scp", "").split()
    if settings.required_scope not in scopes:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Missing scope")

    return User(
        oid=claims["oid"],
        name=claims.get("name"),
        email=claims.get("preferred_username"),
    )