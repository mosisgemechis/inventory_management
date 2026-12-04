"""Email-domain deliverability checks (MX with A/AAAA fallback, per RFC 5321).

Registration and recovery-email flows use this to reject addresses whose domain
does not exist or cannot receive mail. Sign-in never calls it, so an existing
user can always log in quickly even when DNS is slow.

Results are cached in memory for an hour (negative results for ten minutes) and
every lookup is bounded by a short lifetime so a slow resolver can never stall
an HTTP request.
"""
import logging
import time
from dataclasses import dataclass
from typing import Dict, List, Optional, Tuple

import dns.exception
import dns.resolver

from app.config.settings import settings

logger = logging.getLogger(__name__)

_CACHE_TTL_SECONDS = 3600
_NEGATIVE_CACHE_TTL_SECONDS = 600

# Reasons reported by a failed lookup.
REASON_NOT_FOUND = "not_found"
REASON_NO_MAIL = "no_mail"
REASON_TIMEOUT = "timeout"

_COMMON_DOMAINS = (
    "gmail.com",
    "googlemail.com",
    "outlook.com",
    "hotmail.com",
    "live.com",
    "yahoo.com",
    "icloud.com",
    "proton.me",
    "protonmail.com",
    "aol.com",
    "zoho.com",
    "yandex.com",
    "gmx.com",
    "mail.com",
)

# Frequent misspellings seen on mobile keyboards.
_TYPO_MAP = {
    "gmial.com": "gmail.com",
    "gmai.com": "gmail.com",
    "gmail.co": "gmail.com",
    "gmail.con": "gmail.com",
    "gmail.cm": "gmail.com",
    "gmailcom": "gmail.com",
    "gnail.com": "gmail.com",
    "hotmial.com": "hotmail.com",
    "hotmail.co": "hotmail.com",
    "hotmai.com": "hotmail.com",
    "homail.com": "hotmail.com",
    "yaho.com": "yahoo.com",
    "yahoo.co": "yahoo.com",
    "yahooo.com": "yahoo.com",
    "outlok.com": "outlook.com",
    "outlook.co": "outlook.com",
    "outllook.com": "outlook.com",
    "iclould.com": "icloud.com",
    "iclod.com": "icloud.com",
    "protonmai.com": "protonmail.com",
    "zoho.co": "zoho.com",
}


class EmailDomainError(ValueError):
    """Raised when an address's domain cannot receive mail."""


@dataclass(frozen=True)
class DomainOutcome:
    accepts_mail: bool
    reason: str = "ok"
    suggestion: Optional[str] = None


_cache: Dict[str, Tuple[DomainOutcome, float]] = {}


def clear_cache() -> None:
    """Drops cached lookups (used by tests and after resolver changes)."""
    _cache.clear()


def _timeout() -> float:
    return max(0.5, float(settings.EMAIL_DNS_TIMEOUT_SECONDS or 2.5))


def _resolver(timeout: float) -> "dns.resolver.Resolver":
    resolver = dns.resolver.Resolver(configure=True)
    resolver.timeout = timeout
    resolver.lifetime = timeout
    return resolver


def _lookup_mx(domain: str) -> List[str]:
    """Returns MX exchange hostnames; a null MX record yields a single '.'."""
    answer = _resolver(_timeout()).resolve(domain, "MX", search=False)
    exchanges: List[str] = []
    for record in answer:
        exchange = str(getattr(record, "exchange", record)).strip()
        exchanges.append(exchange.lower())
    return exchanges


def _lookup_addresses(domain: str) -> List[str]:
    """Returns A/AAAA addresses used when a domain publishes no MX record."""
    addresses: List[str] = []
    for record_type in ("A", "AAAA"):
        try:
            answer = _resolver(_timeout()).resolve(domain, record_type, search=False)
        except (dns.resolver.NoAnswer, dns.resolver.NXDOMAIN):
            continue
        addresses.extend(str(record).strip() for record in answer)
    return [address for address in addresses if address]


def _has_real_mail_server(exchanges: List[str]) -> bool:
    for exchange in exchanges:
        if exchange.rstrip(".") not in ("", "."):
            return True
    return False


def _edit_distance(left: str, right: str) -> int:
    """Small Levenshtein implementation so typos do not need a dependency."""
    if left == right:
        return 0
    previous = list(range(len(right) + 1))
    for i, l_char in enumerate(left, start=1):
        current = [i]
        for j, r_char in enumerate(right, start=1):
            current.append(
                min(
                    previous[j] + 1,
                    current[j - 1] + 1,
                    previous[j - 1] + (0 if l_char == r_char else 1),
                )
            )
        previous = current
    return previous[-1]


def suggest_domain(domain: str) -> Optional[str]:
    """Returns a likely intended common domain for a misspelled one."""
    clean = domain.strip().lower().rstrip(".")
    if clean in _TYPO_MAP:
        return _TYPO_MAP[clean]
    for candidate in _COMMON_DOMAINS:
        if _edit_distance(clean, candidate) <= 2:
            return candidate
    return None


def _lookup_domain(domain: str) -> DomainOutcome:
    """Performs the real DNS lookups. Exposed for tests via monkeypatching."""
    try:
        exchanges = _lookup_mx(domain)
    except (dns.resolver.NXDOMAIN, dns.resolver.NoAnswer):
        exchanges = []
    except dns.exception.Timeout:
        return DomainOutcome(False, REASON_TIMEOUT, suggest_domain(domain))
    except (dns.resolver.NoNameservers, dns.exception.DNSException) as exc:
        logger.warning("DNS MX lookup failed for %s: %s", domain, exc)
        return DomainOutcome(False, REASON_TIMEOUT, suggest_domain(domain))

    if exchanges and _has_real_mail_server(exchanges):
        return DomainOutcome(True)

    # No MX (or a null MX): fall back to A/AAAA per RFC 5321 §5.1.
    try:
        addresses = _lookup_addresses(domain)
    except dns.resolver.NXDOMAIN:
        return DomainOutcome(False, REASON_NOT_FOUND, suggest_domain(domain))
    except dns.exception.Timeout:
        return DomainOutcome(False, REASON_TIMEOUT, suggest_domain(domain))
    except (dns.resolver.NoNameservers, dns.exception.DNSException) as exc:
        logger.warning("DNS address lookup failed for %s: %s", domain, exc)
        return DomainOutcome(False, REASON_TIMEOUT, suggest_domain(domain))

    if addresses:
        return DomainOutcome(True)

    # Determine whether the domain exists at all so the message is actionable.
    try:
        _resolver(_timeout()).resolve(domain, "NS", search=False)
        reason = REASON_NO_MAIL
    except dns.resolver.NXDOMAIN:
        reason = REASON_NOT_FOUND
    except dns.exception.Timeout:
        return DomainOutcome(False, REASON_TIMEOUT, suggest_domain(domain))
    except (dns.resolver.NoAnswer, dns.resolver.NoNameservers, dns.exception.DNSException):
        reason = REASON_NO_MAIL
    return DomainOutcome(False, reason, suggest_domain(domain))


def _outcome_for(domain: str) -> DomainOutcome:
    now = time.monotonic()
    cached = _cache.get(domain)
    if cached is not None:
        outcome, expires_at = cached
        if expires_at > now:
            return outcome

    outcome = _lookup_domain(domain)
    ttl = _CACHE_TTL_SECONDS if outcome.accepts_mail else _NEGATIVE_CACHE_TTL_SECONDS
    _cache[domain] = (outcome, now + ttl)
    return outcome


def validate_email_domain(email: str) -> None:
    """Raises [EmailDomainError] unless the address's domain can receive mail.

    Syntax is validated separately (schemas), so this only inspects the domain.
    Set EMAIL_DNS_CHECK_ENABLED=false for fully offline environments.
    """
    if not settings.EMAIL_DNS_CHECK_ENABLED:
        return

    domain = (email or "").split("@")[-1].strip().lower().rstrip(".")
    if not domain:
        raise EmailDomainError("Email domain is required.")

    outcome = _outcome_for(domain)
    if outcome.accepts_mail:
        return

    if outcome.reason == REASON_NOT_FOUND:
        message = "Email domain does not exist. Check the spelling of the address."
    elif outcome.reason == REASON_TIMEOUT:
        message = "We could not verify this email domain right now. Please try again."
    else:
        message = "Email domain cannot receive emails."
    if outcome.suggestion:
        message = f"{message} Did you mean {outcome.suggestion}?"
    raise EmailDomainError(message)
