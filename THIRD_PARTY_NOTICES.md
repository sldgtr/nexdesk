# Third-party software in NexDesk

This inventory follows the [Windows packaging script](scripts/package-nexdesk.ps1), [CI workflow](.github/workflows/ci-release.yml), project files and [JavaScript lockfile](pnpm-lock.yaml). A local build can use different runtime and vendor binaries. The [NexDesk license](LICENSE) covers NexDesk's own code. Each dependency retains its own terms.

## Windows networking bundle

CI downloads [EasyTier v2.6.4 for Windows x64](https://github.com/EasyTier/EasyTier/releases/tag/v2.6.4) and checks the archive digest. Packaging copies the entire extracted directory, including files that NexDesk may never invoke.

| Component | Use and terms |
| --- | --- |
| [EasyTier](https://github.com/EasyTier/EasyTier/tree/v2.6.4) | Mesh engine and CLI, plus the web executables present in the vendor directory. [LGPL-3.0](https://github.com/EasyTier/EasyTier/blob/v2.6.4/LICENSE). Preserve the license and make the corresponding source for the shipped version and any changes available as required. |
| [WinDivert](https://reqrypt.org/windivert.html) | Packet diversion for LAN broadcast forwarding. The local archive contains `WinDivert64.sys` 2.2. Upstream offers [LGPLv3 or GPLv2](https://github.com/basil00/WinDivert). Retain the applicable license and source for the driver build. |
| [Wintun](https://www.wintun.net/) | Virtual network adapter. The local `wintun.dll` reports 0.14.1. The [source](https://git.zx2c4.com/wintun/about/) is GPLv2. Prebuilt signed DLLs have separate distribution terms in the upstream binary archive. Check the matching archive before shipping. |
| [Npcap](https://npcap.com/license/) | The local `Packet.dll` identifies itself as Npcap 1.79. This is a separately licensed capture library. The [free edition does not grant general redistribution rights](https://npcap.com/oem/). |

**Before distributing the Windows ZIP**, establish permission for the exact Npcap DLL or exclude it and validate the resulting package. The current script requires the DLL and recursively copies it. Its presence in an upstream ZIP does not establish redistribution permission.

## Runtimes, bindings and application bundles

- `-SelfContained` publishes the .NET 6 desktop runtime. Microsoft distributes [.NET runtime](https://github.com/dotnet/runtime/tree/release/6.0) and [WPF](https://github.com/dotnet/wpf) code under MIT with additional third-party terms. Carry the matching runtime license and third-party notices.
- `-BundleNode` copies the build machine's x64 `node.exe`. [Node.js](https://github.com/nodejs/node/blob/main/LICENSE) uses MIT plus the licenses of bundled components, including V8, OpenSSL and libuv. Use the complete LICENSE from the exact Node release.
- The WPF app uses [Microsoft WebView2](https://www.nuget.org/packages/Microsoft.Web.WebView2/1.0.3719.77). The SDK, loader and installed browser runtime are subject to Microsoft terms. Preserve the SDK's LICENSE.txt and NOTICE.txt. [Vortice.Windows](https://github.com/amerkoleci/Vortice.Windows) 2.4.2 supplies MIT-licensed Direct3D, DXGI and Media Foundation bindings.
- The Node service bundles use [ws](https://github.com/websockets/ws), the [MCP TypeScript SDK](https://github.com/modelcontextprotocol/typescript-sdk) and [Zod](https://github.com/colinhacks/zod) under MIT. The desktop UI uses [React and React DOM](https://github.com/facebook/react) under MIT and [Lucide](https://lucide.dev/license) under ISC with MIT terms for Feather-derived icons.
- TypeScript (Apache-2.0), Vite and esbuild (MIT), Playwright (Apache-2.0) and xUnit.net (Apache-2.0) support development and testing. The network benchmark calls an external [FFmpeg](https://ffmpeg.org/legal.html) build with libx264. Its license depends on build options.

## External streaming applications

The agent can coordinate [Apollo](https://github.com/ClassicOldSong/Apollo), and clients can use [Moonlight Qt](https://github.com/moonlight-stream/moonlight-qt) or [Artemis](https://github.com/ClassicOldSong/moonlight-android). These GPLv3-family applications are installed separately. The Windows packaging script does not fetch or bundle them. NexDesk's native stream host and viewer are built from this repository.

## Release checklist

Inspect the final archive, including transitive JS and NuGet dependencies. Include applicable copyright notices, license texts, binary distribution terms and corresponding source or source offers where required. The packaging script does not automatically collect all of these documents. This inventory alone is insufficient for binary redistribution.
