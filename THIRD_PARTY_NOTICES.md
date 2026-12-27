# Third-party software in NexDesk

The [NexDesk license](LICENSE) covers NexDesk's own code. Each dependency retains its own terms. The [source repository](https://github.com/sldgtr/nexdesk) contains the build scripts and dependency lockfile. Use the tag matching the packaged version in version.json.

## Separately installed networking software

Starting with v0.3.1 the unified Windows ZIP excludes the entire external [EasyTier](https://github.com/EasyTier/EasyTier/releases) distribution. Use NexDesk's engine installation option for mesh networking. The external distribution may contain [WinDivert](https://reqrypt.org/windivert.html), [Wintun](https://www.wintun.net/) and [Npcap](https://npcap.com/license/) components, including Packet.dll. Consult the respective publishers' terms for the exact versions obtained separately. The NexDesk license grants no rights to redistribute those components.

## Files accompanying the unified Windows release

- `licenses/node-LICENSE.txt` contains the Node.js license and bundled component notices.
- `licenses/dotnet-LICENSE.txt`, `licenses/dotnet-THIRD-PARTY-NOTICES.txt` and `licenses/windowsdesktop-LICENSE.txt` come from the published .NET runtime packs.
- `licenses/webview2-LICENSE.txt` and `licenses/webview2-NOTICE.txt` accompany the Microsoft WebView2 SDK components. The Evergreen browser runtime is installed separately.
- `licenses/javascript.txt` collects license and notice files from the pnpm store, including development dependencies. Inclusion in that file does not imply that every package is shipped.

## Native graphics and streaming bindings

[Vortice.Windows](https://github.com/amerkoleci/Vortice.Windows) and [Vortice.Mathematics](https://github.com/amerkoleci/Vortice.Mathematics) — Copyright © Amer Koleci and Contributors

[SharpGen.Runtime and SharpGen.Runtime.COM](https://github.com/SharpGenTools/SharpGenTools) — Copyright (c) 2010-2017 Alexandre Mutel, 2017-2018 Jeremy Koritzinsky

The following MIT terms apply to these bindings.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## JavaScript and development tools

- The Node service bundles use [ws](https://github.com/websockets/ws), the [MCP TypeScript SDK](https://github.com/modelcontextprotocol/typescript-sdk) and [Zod](https://github.com/colinhacks/zod) under MIT. The desktop UI uses [React and React DOM](https://github.com/facebook/react) under MIT and [Lucide](https://lucide.dev/license) under ISC with MIT terms for Feather-derived icons.
- TypeScript (Apache-2.0), Vite and esbuild (MIT), Playwright (Apache-2.0) and xUnit.net (Apache-2.0) support development and testing. The network benchmark calls an external [FFmpeg](https://ffmpeg.org/legal.html) build with libx264. Its license depends on build options.

## External streaming applications

The agent can coordinate [Apollo](https://github.com/ClassicOldSong/Apollo), and clients can use [Moonlight Qt](https://github.com/moonlight-stream/moonlight-qt) or [Artemis](https://github.com/ClassicOldSong/moonlight-android). These GPLv3-family applications are installed separately. The Windows packaging script does not fetch or bundle them. NexDesk's native stream host and viewer are built from this repository.

## Release checklist

Check the final ZIP against its inventory, the source tag and the exact dependency versions. Review any additional transitive terms and source distribution requirements when changing dependencies.
