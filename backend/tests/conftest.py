"""Test configuration.

Every test module talks to a throwaway SQLite file so the suite never touches a
real deployment database and never depends on a running server.
"""

import os
import sys
import tempfile
from pathlib import Path

BACKEND_ROOT = Path(__file__).resolve().parents[1]
if str(BACKEND_ROOT) not in sys.path:
    sys.path.insert(0, str(BACKEND_ROOT))

_TMP_DIR = Path(tempfile.mkdtemp(prefix="gm-inventory-tests-"))

os.environ.setdefault("DATABASE_URL", f"sqlite:///{(_TMP_DIR / 'tests.db').as_posix()}")
os.environ.setdefault("JWT_SECRET", "test-only-jwt-secret")
os.environ.setdefault("ENVIRONMENT", "development")
# No DNS lookups or mail delivery from the test suite.
os.environ.setdefault("EMAIL_DNS_CHECK_ENABLED", "false")
os.environ.setdefault("RESEND_API_KEY", "")
os.environ.setdefault("SMTP_HOST", "")
