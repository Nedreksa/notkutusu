from functools import lru_cache

from google.cloud import firestore

from .config import settings


@lru_cache
def get_db() -> firestore.Client:
    return firestore.Client(project=settings.gcp_project)


def user_col(oid: str, name: str) -> firestore.CollectionReference:
    """users/{oid}/{name} -- her kullanıcı yalnızca kendi verisine erişir."""
    return get_db().collection("users").document(oid).collection(name)