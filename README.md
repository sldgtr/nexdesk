# NexDesk

[简体中文](./README.zh-CN.md) · [Windows releases](https://github.com/sldgtr/nexdesk/releases) · [Self-hosting](deploy/DEPLOY.md) · [Security](SECURITY.md)

NexDesk combines remote desktop, a private LAN for games and an MCP server in one Windows client. Run your own signaling service, approve a one-time support session or pair machines you control. The same agent handles desktop input, file transfers and scoped automation.

The repository contains **76,000+ lines** of application, infrastructure and test code. The [WP-08-R2 validation log](docs/route-b/PROGRESS.md) records **492 automated checks** across TypeScript, Playwright, native streaming, the Windows app and setup. Hardware tests run separately from CPU-only CI.

## Connect two Windows PCs

1. Extract the entire `NexDesk-Unified-win-x64.zip` archive and launch `NexDesk.exe` on both PCs. For the installer, see [setup and rollback](native/NexDesk.Setup/README.md).
2. Point both clients at the same signaling server. The default `ws://127.0.0.1:18790/ws` stays on the local machine. For a shared deployment, [run the server](deploy/DEPLOY.md) behind TLS and set `NEXDESK_SERVER` to its `wss://` address.
3. For temporary assistance, share the nine-digit device ID and six-digit code privately. Check the requester before granting access. Remember a controller only if you intend to allow future connections without a fresh code. Revoking trust on the host disconnects it.
4. For LAN games, set up the optional engine below, create a room and share its `NXM1-` invitation with the other players. Creating an adapter and forwarding LAN broadcasts require administrator rights.

**Installing or updating Windows v0.3.1** requires the new `NexDesk.Setup.exe` from [Releases](https://github.com/sldgtr/nexdesk/releases). The portable ZIP can still be extracted directly.

### Optional LAN game engine

The v0.3.1 Windows bundle omits EasyTier. Remote desktop works without it. On first use, open the LAN games tab and select **下载并安装 EasyTier** if no existing engine was found. NexDesk downloads the Windows x64 ZIP from [EasyTier v2.6.4 on GitHub](https://github.com/EasyTier/EasyTier/releases/tag/v2.6.4) and verifies its pinned SHA-256 before extraction. Review the licenses of EasyTier and its included components yourself. NexDesk does not accept them for you.

The portable app also accepts a trusted local distribution. Set `NEXDESK_EASYTIER_DIR` to its extracted folder and restart NexDesk from the tray. The installed app ignores this override. Use the in-app download or an existing installation in `%ProgramFiles%\EasyTier`. Keep both executables and their accompanying runtime files together.

## How a session works

| Layer | Responsibility |
| --- | --- |
| [Signaling](apps/signaling-server) and [protocol](packages/protocol) | Register devices, exchange connection tickets, negotiate permission scopes and relay traffic when a direct path fails. |
| [Agent](apps/agent) and [WinBridge](native/NexDesk.WinBridge) | Enforce session permissions on the host, capture screens, inspect Windows UI Automation trees and inject input. The host has local approval prompts and a stop control. |
| [Windows app](native/NexDesk.App) and [React UI](apps/desktop-ui) | Host the desktop in WPF and WebView2, switch monitors, manage trust and display route diagnostics. |
| [Native stream core](native/NexDesk.Stream.Core), [host](native/NexDesk.Stream.Host) and [viewer](native/NexDesk.Stream.Viewer) | Implement a separate UDP media path with GPU capture, HEVC, adaptive bitrate, audio and AES-GCM packet protection. |
| [Mesh](native/NexDesk.Mesh) | Manage EasyTier rooms, route priority, adapter metrics, game ports and broadcast forwarding. |
| [Android companion](apps/android-companion) | Wake devices, run shortcuts and hand off to Artemis. |

The interactive desktop supports H.264 and snapshot fallback. High-refresh mode can request up to **144 FPS**. Display refresh, encoder capacity and network conditions determine the delivered rate. Relay and WebRTC support depend on both peers and the gateway. ICE discovery can expose your public IP to a STUN provider. Set `NEXDESK_STUN` to select a server or `NEXDESK_RTC=0` to disable ICE.

Clipboard synchronization starts off. File transfers are limited to 256 MiB per file. Uploads use a temporary file and SHA-256 verification. If the connection drops before an acknowledgement, inspect the destination before retrying a write, command or keystroke.

## CLI and MCP

[apps/cli-mcp](apps/cli-mcp) provides the `nexdesk` CLI, a local gateway and the `nexdesk-mcp` stdio server. After building, configure an MCP client to launch `node` with the absolute path to `apps/cli-mcp/dist/mcp.js` as its argument. Use the same signaling configuration as the desktop. Keep credentials out of shared client configuration.

The [server](apps/cli-mcp/src/mcp.ts) registers **34 tools**. Each name below starts with `nexdesk_`.

| Scope | Tool suffixes |
| --- | --- |
| Sessions | `list_devices`, `saved_hosts`, `connect_owned`, `connect_trusted`, `connect_assist`, `disconnect` |
| Diagnostics and power | `mesh_status`, `sys_info`, `transport_info`, `wol` |
| Commands and files | `exec`, `fs_list`, `fs_read`, `fs_write`, `fs_push`, `fs_pull` |
| Observation | `screenshot`, `ui_windows`, `ui_tree`, `ui_summary`, `ui_wait` |
| Interaction | `input_click`, `input_scroll`, `input_type`, `input_hotkey`, `tap_target`, `input_target`, `launch_app`, `act_and_observe` |
| Clipboard and streaming | `clipboard_get`, `clipboard_set`, `stream_prepare`, `stream_status`, `stream_privacy` |

Start with device discovery, select the intended host and connect under the appropriate trust model. Inspect the UI before acting and verify the result afterward. Permission checks and host prompts still apply. Command guardrails can block high-risk operations or require local confirmation. Treat screen contents and clipboard text as untrusted input.

## Build and test

Use Windows x64, Node.js 24, pnpm 11 and the .NET 6 SDK. The installer also needs .NET Framework 4.7.2 reference assemblies. See [EasyTierLocator](native/NexDesk.Mesh/Core/EasyTierLocator.cs) for the optional download URL and SHA-256.

```powershell
pnpm install --frozen-lockfile
pnpm build
pnpm build:winbridge
pnpm build:app
pnpm test
pnpm test:rtc
pnpm test:liveness
pnpm --filter @nexdesk/desktop-ui exec playwright install chromium
pnpm test:desktop
pnpm test:e2e
dotnet test native/NexDesk.App/Tests
dotnet test native/NexDesk.Mesh.Tests
dotnet test native/NexDesk.Stream.Tests -c Release --filter "Category!=HardwareGpu"
```

Run the native stream suite without the filter on a compatible GPU. For a local build of the portable package, follow the prerequisites in [the packaging script](scripts/package-nexdesk.ps1), then run:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/package-nexdesk.ps1 -SelfContained -BundleNode
node scripts/package-smoke.mjs release/NexDesk-Unified-win-x64
```

## License

NexDesk is licensed under [GPL-3.0-or-later](LICENSE). Review [third-party notices](THIRD_PARTY_NOTICES.md) before distributing binaries.
