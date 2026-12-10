# Security policy

## Supported versions

Security fixes are developed on `main` and intended for the next qualified
release. Use the latest published stable Android release from
[GitHub Releases](https://github.com/piggei/spookyfolio/releases).
Older versions are not maintained as separate security branches.
Experimental iOS builds are reviewed on a best-effort basis; physical device
qualification is not yet complete. Development fixes are not automatically
present in previously published packages.

## Reporting a vulnerability

Use GitHub's [private vulnerability reporting form](https://github.com/piggei/spookyfolio/security/advisories/new).
Please do not report exploitable details in public issues, discussions or pull
requests. The [Security tab](https://github.com/piggei/spookyfolio/security)
provides the security policy and advisories.

Include the app version and build from About, platform and OS version,
backend type/version, affected source revision if known, prerequisites,
sanitized reproduction steps, expected behavior, observed behavior, and
potential impact. Use a disposable test instance, account and synthetic
portfolio. Never send live access tokens, JWTs, signing keys, authentication
responses, private server addresses or real financial records, even in a
private report. Test only systems you own or are authorized to test.

The maintainer reviews reports on a best-effort basis and coordinates fixes
and disclosure through GitHub security advisories. Please allow reasonable
time to investigate and coordinate disclosure. No fixed response time,
bug bounty or guarantee of immediate remediation is offered.

Report vulnerabilities in Ghostfolio or another backend to its own maintainers.
For ordinary application bugs without security impact, use the public issue
tracker with sanitized diagnostic information.

## Security model and limitations

Spookyfolio is a client of a user-selected Ghostfolio server, not a financial
custodian or a replacement for backend authorization. Prefer HTTPS with a
valid certificate on every network. Literal private/loopback IPv4 HTTP
addresses remain a compatibility option; HTTP cannot protect credentials,
financial data or write requests from observation or modification. See
[connection security](docs/connection-security.md).

The project has undergone a maintainer-directed source and release-process
security review. This is not an independent penetration test, certification
or guarantee that every vulnerability has been found. See
[native privacy](docs/native-privacy.md) and
[repository security](docs/repository-security.md) for implemented controls
and outstanding qualification boundaries.
