# Connection security

## Recommended setup

Use HTTPS for Ghostfolio Cloud, remote servers **and local self-hosted
servers**. Configure TLS on the server or a trusted reverse proxy and use
a URL matching a certificate trusted by the mobile device. HTTPS protects
the connection to that endpoint; secure the remaining path between a
reverse proxy and the backend as well. Keep the backend, mobile OS and
application updated. Do not disable certificate validation to work around a
configuration problem.

## Compatibility with local HTTP

The client accepts HTTPS URLs and, for local compatibility, HTTP only for
canonical literal IPv4 addresses in the private ranges 10.0.0.0/8,
172.16.0.0/12, 192.168.0.0/16 or loopback 127.0.0.0/8.
HTTP hostnames, public IPv4 addresses, embedded credentials, query strings,
fragments and non-root URL paths are not accepted. The address identifies a
server, not a cryptographically authenticated identity.

The app warns about cleartext connections during setup and login. HTTP
remains unencrypted: anyone able to observe or manipulate the network
path may read the permanent security token, session bearer token,
portfolio records and requests, modify responses or interfere with financial
record changes. A private IP, home Wi-Fi, firewall or an isolated VLAN is
not itself encryption. A VPN can protect the tunneled segment, but cannot
authenticate an unprotected backend beyond that segment.

Saved credentials are used for automatic session restoration, including
after restarting the application. When a saved HTTP address is reused by
another host or the local network is hostile, credentials may be sent to a
different endpoint. Restrict HTTP use to controlled test environments with
disposable credentials; prefer HTTPS for real portfolios. Sign out before
repurposing an address or moving to a different server. If credentials may
have been exposed, revoke or regenerate them on the backend, then sign in
again over HTTPS. Local sign-out does not revoke a backend token.

No mandatory TLS migration, new certificate-trust exception, certificate
pinning, VPN requirement or change to the accepted URL policy is introduced
by this documentation. The known residual HTTP risk remains an explicit
compatibility trade-off, not a fully mitigated finding.

## Credential handling

The permanent security token and server URL are stored using platform
secure storage; the JWT is held in the active session. Android backup
exclusions and credential-screen protections reduce accidental exposure.
They do not protect compromised devices, every possible capture method,
or tokens already copied into another application. If local credential
cleanup cannot be confirmed, the app displays a warning and offers another
cleanup attempt; follow the warning and revoke the backend credential
when necessary.

See the [security policy](../SECURITY.md) for private vulnerability reports
and [native privacy](native-privacy.md) for platform-specific limitations.
