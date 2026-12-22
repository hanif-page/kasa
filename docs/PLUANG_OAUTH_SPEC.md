# Pluang MCP — Verified OAuth 2.1 + PKCE Discovery Metadata

> Probed live on 2026-12-22 via RFC 9728 and RFC 8414 discovery endpoints.

## 1. RFC 9728 Protected Resource Metadata
- **Endpoint:** `GET https://mcp.pluang.com/.well-known/oauth-protected-resource`
- **Resource:** `https://mcp.pluang.com/mcp` (`POST`, `DELETE` — MCP Streamable HTTP)
- **Authorization Server:** `https://mcp.pluang.com/`
- **Supported Scopes:** `market:read`, `portfolio:read`, `trade:write`
- **Kasa Requested Scopes (Strict Read-Only):** `portfolio:read market:read` *(NEVER request `trade:write`)*
- **Bearer Method:** `Authorization: Bearer <access_token>` header

## 2. RFC 8414 Authorization Server Metadata
- **Endpoint:** `GET https://mcp.pluang.com/.well-known/oauth-authorization-server`
- **Issuer:** `https://mcp.pluang.com/`
- **Authorization Endpoint:** `https://mcp.pluang.com/authorize`
- **Token Endpoint:** `https://mcp.pluang.com/token`
- **Dynamic Client Registration (RFC 7591):** `https://mcp.pluang.com/register`
- **Token Revocation Endpoint:** `https://mcp.pluang.com/revoke` *(call on Pluang Sync disable)*
- **Grant Types:** `authorization_code`, `refresh_token`
- **PKCE:** `S256` (`code_challenge_method=S256`)
- **Token Auth Methods:** `client_secret_post`, `client_secret_basic` *(confidential client: persist DCR `client_id` + `client_secret` on the Rust backend)*

## 3. How to Re-Verify Anytime
```bash
curl -sS https://mcp.pluang.com/.well-known/oauth-protected-resource
curl -sS https://mcp.pluang.com/.well-known/oauth-authorization-server
```
