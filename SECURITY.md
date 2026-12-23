# Security policy

## Report a vulnerability privately

Use [GitHub private vulnerability reporting](https://github.com/sldgtr/nexdesk/security/advisories/new) if available. If the form is disabled, ask the maintainer for a private contact in a public issue with no technical details. Keep the report and reproduction material private until a fix or mitigation is coordinated.

Include the release or commit, Windows version, affected component, connection type, permissions granted, expected behavior and observed impact. Provide minimal reproduction steps using devices and accounts you control. State whether the issue survives disconnecting or revoking trust.

Remove credentials, recovery codes, invitations, device identifiers, IP addresses, personal paths, screenshots and clipboard contents from attachments. Never send a live access code or an unredacted configuration directory.

## Deployment boundaries

- Check the latest release and the current source when reporting an issue. There is no published backport schedule.
- Use TLS for remote signaling. Keep the control gateway and agent management interfaces local. Restrict access to configuration files, audit logs and MCP clients.
- Grant only the permissions needed for the session. Treat access to shell execution, file writes, clipboard and input as privileged. Review requests on the host before granting persistent trust.
- Review the runtime and driver versions in each bundle. Self-contained builds carry their own runtime, so a machine-wide update alone may leave the packaged copy unchanged.

## If you suspect unauthorized control

Stop the session from the host, revoke saved trust and review active logins. Isolate the machine if control persists. Rotate affected credentials from a trusted device, preserve relevant audit records privately and inspect the results of in-flight commands and transfers before reconnecting.
