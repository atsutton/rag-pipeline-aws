import os
import json
import urllib.request
from jose import jwt, JWTError
from fastapi import HTTPException, Security
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials

COGNITO_REGION = os.environ.get("COGNITO_REGION", "us-east-1")
COGNITO_USER_POOL_ID = os.environ.get("COGNITO_USER_POOL_ID", "")
ISSUER = f"https://cognito-idp.{COGNITO_REGION}.amazonaws.com/{COGNITO_USER_POOL_ID}"
JWKS_URL = f"{ISSUER}/.well-known/jwks.json"

_jwks = None
_bearer = HTTPBearer()


def _get_jwks():
    """Fetch and cache the Cognito JWKS (via NAT Gateway)."""
    global _jwks
    if _jwks is None:
        with urllib.request.urlopen(JWKS_URL) as resp:
            _jwks = json.loads(resp.read())
    return _jwks


def verify_token(credentials: HTTPAuthorizationCredentials = Security(_bearer)):
    """FastAPI dependency that validates a Cognito JWT."""
    token = credentials.credentials
    jwks = _get_jwks()

    try:
        payload = jwt.decode(
            token,
            jwks,
            algorithms=["RS256"],
            issuer=ISSUER,
            options={"verify_aud": False},
        )
        return payload
    except JWTError as e:
        raise HTTPException(status_code=401, detail=f"Invalid token: {e}")
