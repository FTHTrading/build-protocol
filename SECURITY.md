# Security Policy

## Reporting a Vulnerability
Report suspected vulnerabilities privately to the UnyKorn LLC repository owner (`kevan.burns@fthtrading.com`). Do not open a public issue, and do not disclose vulnerability details outside authorized channels until remediated.

## Secret Hygiene
- Never commit private keys, seeds, mnemonics, API tokens, certificates, `.env`, or `.dev.vars` files.
- Use environment variables or secret managers for runtime configuration; commit only `.env.example` templates with placeholder values.
- If a secret is committed inadvertently, rotate it immediately at the issuer before purging git history.
