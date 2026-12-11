"""S3 client for the API.

On Cloud Run the API has no AWS keys: it exchanges its Google identity token
for short-lived AWS credentials (AssumeRoleWithWebIdentity). Locally it falls
back to the default AWS credential chain.
"""

import os
import threading
import time

import boto3
from botocore.config import Config

from .config import settings

_lock = threading.Lock()
_client = None
_expires_at = 0.0


def _federated_session() -> tuple[boto3.Session, float]:
    import google.auth.transport.requests
    from google.oauth2 import id_token

    token = id_token.fetch_id_token(
        google.auth.transport.requests.Request(), audience="notkutusu-aws"
    )
    sts = boto3.client("sts", region_name=settings.aws_region)
    creds = sts.assume_role_with_web_identity(
        RoleArn=settings.aws_role_arn,
        RoleSessionName="notkutusu-api",
        WebIdentityToken=token,
        DurationSeconds=3600,
    )["Credentials"]
    session = boto3.Session(
        aws_access_key_id=creds["AccessKeyId"],
        aws_secret_access_key=creds["SecretAccessKey"],
        aws_session_token=creds["SessionToken"],
        region_name=settings.aws_region,
    )
    return session, creds["Expiration"].timestamp()


def s3():
    """Returns a cached S3 client, refreshing credentials 15 min before expiry."""
    global _client, _expires_at
    with _lock:
        if _client is None or time.time() > _expires_at - 900:
            if settings.aws_role_arn and os.environ.get("K_SERVICE"):
                session, _expires_at = _federated_session()
            else:
                session, _expires_at = boto3.Session(region_name=settings.aws_region), time.time() + 3600
            _client = session.client(
                "s3",
                config=Config(signature_version="s3v4", s3={"addressing_style": "virtual"}),
            )
        return _client


def presign_get(key: str, expires: int = 900) -> str:
    return s3().generate_presigned_url(
        "get_object", Params={"Bucket": settings.uploads_bucket, "Key": key}, ExpiresIn=expires
    )


def presign_put(key: str, content_type: str, expires: int = 900) -> str:
    return s3().generate_presigned_url(
        "put_object",
        Params={"Bucket": settings.uploads_bucket, "Key": key, "ContentType": content_type},
        ExpiresIn=expires,
    )


def delete_objects(keys: list[str]) -> None:
    keys = [k for k in keys if k]
    if keys:
        s3().delete_objects(
            Bucket=settings.uploads_bucket,
            Delete={"Objects": [{"Key": k} for k in keys]},
        )