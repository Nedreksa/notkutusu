import os
from dotenv import load_dotenv

load_dotenv()  # lokal geliştirmede .env'yi okur; Cloud Run'da env zaten verilir


class Settings:
    tenant_id: str = os.environ["ENTRA_TENANT_ID"]
    api_client_id: str = os.environ["ENTRA_API_CLIENT_ID"]
    gcp_project: str = os.environ["GOOGLE_CLOUD_PROJECT"]
    aws_region: str = os.environ.get("AWS_REGION", "eu-north-1")
    uploads_bucket: str = os.environ.get("UPLOADS_BUCKET", "")
    aws_role_arn: str = os.environ.get("AWS_ROLE_ARN", "")
    callback_hmac: str = os.environ.get("CALLBACK_HMAC", "")
    required_scope: str = "access_as_user"
    allowed_origins: list[str] = [
        o.strip() for o in os.environ.get("ALLOWED_ORIGINS", "").split(",") if o.strip()
    ]

    @property
    def issuer(self) -> str:
        return f"https://login.microsoftonline.com/{self.tenant_id}/v2.0"

    @property
    def jwks_url(self) -> str:
        return f"https://login.microsoftonline.com/{self.tenant_id}/discovery/v2.0/keys"


settings = Settings()