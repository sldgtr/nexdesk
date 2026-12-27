[CmdletBinding()]
param(
    [switch]$SelfContained,
    [switch]$BundleNode,
    [switch]$Rebuild,
    [ValidatePattern('^v?[0-9]+\.[0-9]+\.[0-9]+([-+][a-zA-Z0-9.-]+)?$')][string]$Version = '0.0.0-local',
    [string]$NodeLicensePath,
    [string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$releaseDir = if ($OutputDirectory) { [IO.Path]::GetFullPath($OutputDirectory) } else { Join-Path $repoRoot 'release' }
$packageName = 'NexDesk-Unified-win-x64'
$appProject = Join-Path $repoRoot 'native/NexDesk.App/NexDesk.App.csproj'
$bridgeProject = Join-Path $repoRoot 'native/NexDesk.WinBridge/NexDesk.WinBridge.csproj'
$streamHostProject = Join-Path $repoRoot 'native/NexDesk.Stream.Host/NexDesk.Stream.Host.csproj'
$streamViewerProject = Join-Path $repoRoot 'native/NexDesk.Stream.Viewer/NexDesk.Stream.Viewer.csproj'
$bridgeDir = Join-Path $repoRoot 'native/NexDesk.WinBridge/bin/Release/net6.0-windows'
$utf8 = [Text.UTF8Encoding]::new($false)

function Copy-PackageNotices {
    $licenses = New-Item -ItemType Directory -Path (Join-Path $packageDir 'licenses')
    foreach ($name in @('LICENSE', 'THIRD_PARTY_NOTICES.md')) {
        Copy-Item -LiteralPath (Join-Path $repoRoot $name) -Destination $packageDir
    }

    # Use the publish inputs, not the newest version found in the NuGet cache.
    $assets = Get-Content -Raw -LiteralPath (Join-Path $repoRoot 'native/NexDesk.App/obj/project.assets.json') | ConvertFrom-Json
    function Copy-NuGetNotice($relative, $target) {
        foreach ($root in $assets.packageFolders.PSObject.Properties.Name) {
            $source = Join-Path $root $relative
            if (Test-Path -LiteralPath $source -PathType Leaf) {
                Copy-Item -LiteralPath $source -Destination (Join-Path $licenses.FullName $target)
                return
            }
        }
        throw "Missing NuGet notice: $relative"
    }
    $webview = $assets.libraries.PSObject.Properties | Where-Object Name -Like 'Microsoft.Web.WebView2/*'
    Copy-NuGetNotice "$($webview.Value.path)/LICENSE.txt" 'webview2-LICENSE.txt'
    Copy-NuGetNotice "$($webview.Value.path)/NOTICE.txt" 'webview2-NOTICE.txt'
    if ($SelfContained) {
        $config = Get-Content -Raw -LiteralPath (Join-Path $packageDir 'NexDesk.runtimeconfig.json') | ConvertFrom-Json
        $frameworks = $config.runtimeOptions.includedFrameworks
        $core = ($frameworks | Where-Object name -EQ 'Microsoft.NETCore.App').version
        $desktop = ($frameworks | Where-Object name -EQ 'Microsoft.WindowsDesktop.App').version
        if (!$core -or !$desktop) { throw 'Missing self-contained .NET runtime versions.' }
        Copy-NuGetNotice "microsoft.netcore.app.runtime.win-x64/$core/LICENSE.TXT" 'dotnet-LICENSE.txt'
        Copy-NuGetNotice "microsoft.netcore.app.runtime.win-x64/$core/THIRD-PARTY-NOTICES.TXT" 'dotnet-THIRD-PARTY-NOTICES.txt'
        Copy-NuGetNotice "microsoft.windowsdesktop.app.runtime.win-x64/$desktop/LICENSE" 'windowsdesktop-LICENSE.txt'
    }
    if ($BundleNode) {
        $nodeVersion = & $nodeExe --version
        if ($nodeVersion -notmatch '^v\d+\.\d+\.\d+$') { throw 'Unrecognized Node.js release.' }
        $target = Join-Path $licenses.FullName 'node-LICENSE.txt'
        $source = Join-Path (Split-Path -Parent $nodeExe) 'LICENSE'
        if ($NodeLicensePath) { $source = $NodeLicensePath }
        if ($NodeLicensePath -or (Test-Path -LiteralPath $source -PathType Leaf)) {
            Copy-Item -LiteralPath $source -Destination $target
        } else {
            # Windows MSI installations can omit the LICENSE shipped in the official ZIP.
            Invoke-WebRequest -UseBasicParsing "https://raw.githubusercontent.com/nodejs/node/$nodeVersion/LICENSE" -OutFile $target
        }
        $terms = [IO.File]::ReadAllText($target)
        if ($terms -notmatch 'Node\.js' -or $terms -notmatch 'OpenSSL' -or $terms -notmatch 'libuv' -or $terms -notmatch 'V8') {
            throw "Expected complete Node.js $nodeVersion license and third-party notices."
        }
    }

    # Include transitive package notices too. Do not follow pnpm dependency junctions.
    $texts = [Text.StringBuilder]::new()
    $found = @{}
    foreach ($entry in Get-ChildItem -LiteralPath $pnpmStore -Directory -Attributes !ReparsePoint | Sort-Object Name) {
        $modules = Join-Path $entry.FullName 'node_modules'
        if (!(Test-Path -LiteralPath $modules -PathType Container)) { continue }
        $packages = Get-ChildItem -LiteralPath $modules -Directory -Attributes !ReparsePoint | ForEach-Object {
            if ($_.Name.StartsWith('@')) { Get-ChildItem -LiteralPath $_.FullName -Directory -Attributes !ReparsePoint }
            else { $_ }
        }
        foreach ($pkg in $packages) {
            $manifest = Join-Path $pkg.FullName 'package.json'
            if (!(Test-Path -LiteralPath $manifest -PathType Leaf)) { continue }
            $info = Get-Content -LiteralPath $manifest -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($file in Get-ChildItem -LiteralPath $pkg.FullName -File -Attributes !ReparsePoint | Sort-Object Name) {
                if ($file.Name -notmatch '^(licen[cs]e|notice|copying)([.-].*)?$' -or !$file.Length) { continue }
                if ($file.Name -match '^licen[cs]e') { $found[$info.name] = $true }
                [void]$texts.AppendLine("=== $($info.name)@$($info.version) / $($file.Name) ===")
                [void]$texts.AppendLine([IO.File]::ReadAllText($file.FullName))
            }
        }
    }
    foreach ($name in @('ws', '@modelcontextprotocol/sdk', 'zod', 'react', 'react-dom', 'scheduler', 'lucide-react')) {
        if (!$found[$name]) { throw "Missing JavaScript license: $name" }
    }
    [IO.File]::WriteAllText((Join-Path $licenses.FullName 'javascript.txt'), $texts.ToString(), $utf8)
}

function Publish-StreamComponent {
    param(
        [Parameter(Mandatory = $true)][string]$Project,
        [Parameter(Mandatory = $true)][string]$Name,
        [switch]$SelfContained,
        [Parameter(Mandatory = $true)][string]$RuntimeDir,
        [Parameter(Mandatory = $true)][string]$WorkDir
    )
    # Each stream component gets its own temp intermediate/bin output so builds never share stale
    # assets, while its publish output lands next to WinBridge in the shared runtime directory
    # (self-contained publishes overwrite identical .NET runtime files instead of duplicating them).
    # Note: MSBuildProjectExtensionsPath is intentionally NOT overridden — the projects reference
    # NexDesk.Stream.Core, and a shared extensions path would make both projects restore their
    # NuGet g.props into the same folder, dropping the Vortice PackageReference imports.
    $obj = Join-Path $WorkDir "$Name-build/obj/"
    $bin = Join-Path $WorkDir "$Name-build/bin/"
    $publishArguments = @('publish', $Project, '-c', 'Release', '-o', $RuntimeDir, '-p:DebugType=None',
        "-p:IntermediateOutputPath=$obj", "-p:OutputPath=$bin")
    if ($SelfContained) { $publishArguments += @('-r', 'win-x64', '--self-contained', 'true') }
    else { $publishArguments += @('--self-contained', 'false') }
    & dotnet @publishArguments
    if ($LASTEXITCODE -ne 0) { throw "NexDesk $Name publish failed." }
}

& (Join-Path $PSScriptRoot 'start-nexdesk.ps1') -BuildOnly -Rebuild:$Rebuild
$nodeCommand = Get-Command node.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $nodeCommand) { throw 'Node.js 22 or later is required to bundle NexDesk.' }
$nodeExe = $nodeCommand.Source
& $nodeExe -e 'if (parseInt(process.versions.node, 10) < 22) process.exit(1)'
if ($LASTEXITCODE -ne 0) { throw 'NexDesk requires Node.js 22 or later.' }
if ($BundleNode -and (& $nodeExe -p 'process.arch') -ne 'x64') {
    throw 'Bundling Node.js for win-x64 requires an x64 node.exe.'
}

$pnpmStore = Join-Path $repoRoot 'node_modules/.pnpm'
$esbuild = Get-ChildItem -LiteralPath $pnpmStore -Directory -Filter 'esbuild@*' -ErrorAction SilentlyContinue |
    ForEach-Object { Join-Path $_.FullName 'node_modules/esbuild/bin/esbuild' } |
    Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
if (-not $esbuild) { throw 'Could not find the workspace esbuild. Run pnpm install.' }

New-Item -ItemType Directory -Force -Path $releaseDir | Out-Null
$releaseDir = (Resolve-Path -LiteralPath $releaseDir).Path
$stageDir = Join-Path $releaseDir $packageName
$zipPath = Join-Path $releaseDir "$packageName.zip"
$workDir = Join-Path $releaseDir ('.nexdesk-unified-' + [Guid]::NewGuid().ToString('N'))
$packageDir = Join-Path $workDir $packageName
$runtimeDir = Join-Path $packageDir 'runtime'
$workZip = Join-Path $workDir "$packageName.zip"
$previousStage = Join-Path $workDir 'previous-package'
$previousZip = Join-Path $workDir 'previous.zip'
$preserveWorkDir = $false

New-Item -ItemType Directory -Path $runtimeDir -Force | Out-Null
try {
    $contained = if ($SelfContained) { 'true' } else { 'false' }
    & dotnet publish $appProject -c Release -r win-x64 --self-contained $contained -o $packageDir -p:DebugType=None
    if ($LASTEXITCODE -ne 0) { throw 'NexDesk desktop publish failed.' }

    $setupDir = Join-Path $workDir 'setup'
    & dotnet publish (Join-Path $repoRoot 'native/NexDesk.Setup/NexDesk.Setup.csproj') -c Release -o $setupDir
    if ($LASTEXITCODE -ne 0) { throw 'NexDesk Setup publish failed.' }
    Copy-Item -LiteralPath (Join-Path $setupDir 'NexDesk.Setup.exe') -Destination $packageDir
    $bootDir = Join-Path $packageDir 'boot-presence'
    & dotnet publish (Join-Path $repoRoot 'native/NexDesk.BootPresence/NexDesk.BootPresence.csproj') -c Release -r win-x64 --self-contained $contained -o $bootDir -p:DebugType=None
    if ($LASTEXITCODE -ne 0) { throw 'NexDesk BootPresence publish failed.' }
    Copy-Item -LiteralPath (Join-Path $repoRoot 'native/NexDesk.BootPresence/README.md') -Destination $bootDir
    $metadata = [ordered]@{ version = $Version.TrimStart('v'); platform = 'win-x64'; protocol = 1; minimumUpdater = 2 }
    [IO.File]::WriteAllText((Join-Path $packageDir 'version.json'), ($metadata | ConvertTo-Json), $utf8)

    if ($SelfContained) {
        $bridgeObj = Join-Path $workDir 'bridge-build/obj/'
        $bridgeBin = Join-Path $workDir 'bridge-build/bin/'
        & dotnet publish $bridgeProject -c Release -r win-x64 --self-contained true -o $runtimeDir -p:DebugType=None `
            "-p:IntermediateOutputPath=$bridgeObj" "-p:MSBuildProjectExtensionsPath=$bridgeObj" "-p:OutputPath=$bridgeBin"
        if ($LASTEXITCODE -ne 0) { throw 'NexDesk WinBridge publish failed.' }
    } else {
        Get-ChildItem -LiteralPath $bridgeDir -File | Where-Object Extension -NE '.pdb' |
            Copy-Item -Destination $runtimeDir
    }

    # Native low-latency streaming host & viewer share the runtime directory with WinBridge.
    Publish-StreamComponent -Project $streamHostProject -Name 'StreamHost' -SelfContained:$SelfContained -RuntimeDir $runtimeDir -WorkDir $workDir
    Publish-StreamComponent -Project $streamViewerProject -Name 'StreamViewer' -SelfContained:$SelfContained -RuntimeDir $runtimeDir -WorkDir $workDir

    $bundles = @('apps/signaling-server/dist/index.js', 'apps/cli-mcp/dist/cli.js',
        'apps/cli-mcp/dist/mcp.js', 'apps/agent/dist/index.js')
    $esmBanner = "import { createRequire as nodeCreateRequire } from 'node:module'; const require = nodeCreateRequire(import.meta.url);"
    Push-Location -LiteralPath $repoRoot
    try {
        foreach ($entry in $bundles) {
            $output = Join-Path $runtimeDir $entry
            & $nodeExe $esbuild $entry --bundle --platform=node --format=esm --target=node22 "--banner:js=$esmBanner" "--outfile=$output"
            if ($LASTEXITCODE -ne 0) { throw "NexDesk bundle failed: $entry" }
        }
    } finally {
        Pop-Location
    }
    [IO.File]::WriteAllText((Join-Path $runtimeDir 'package.json'), '{"private":true,"type":"module"}', $utf8)

    $uiParent = Join-Path $runtimeDir 'apps/desktop-ui'
    New-Item -ItemType Directory -Path $uiParent -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $repoRoot 'apps/desktop-ui/dist') -Destination $uiParent -Recurse
    Copy-PackageNotices
    if ($BundleNode) { Copy-Item -LiteralPath $nodeExe -Destination (Join-Path $runtimeDir 'node.exe') }

    foreach ($file in @('NexDesk.exe', 'runtime/NexDesk.WinBridge.exe',
            'runtime/NexDesk.Stream.Host.exe', 'runtime/NexDesk.Stream.Viewer.exe',
            'runtime/apps/desktop-ui/dist/index.html')) {
        if (-not (Test-Path -LiteralPath (Join-Path $packageDir $file) -PathType Leaf)) { throw "Missing package output: $file" }
    }

    $dotnetRequirement = if ($SelfContained) { '已随包附带 .NET 6 Desktop Runtime。' }
        else { '请安装 .NET 6 Desktop Runtime（x64）。' }
    $nodeRequirement = if ($BundleNode) { '已随包附带 Node.js（x64）。' }
        else { '请安装 Node.js 22 或更高版本，并将 node.exe 加入 PATH。' }
    $readme = @"
NexDesk 统一桌面版（Windows x64）

1. 便携使用请完整解压后双击 NexDesk.exe。安装或维护正式发行版请运行 NexDesk.Setup.exe。Windows UAC 提示用于启动虚拟网卡和远控输入。
2. 系统需要 Microsoft Edge WebView2 Runtime。$dotnetRequirement $nodeRequirement
3. “本机协助”显示本机协助码和 PIN。“异地联机”可以创建房间或粘贴房间邀请码。
4. 新设备默认使用本机信令。跨机协助时，在专业模式下为两台设备填写同一台可访问的信令服务器地址。
5. 关闭窗口默认收起到系统托盘。托盘菜单的“退出”会停止本应用启动的远控和虚拟局域网进程。

异地联机需要单独安装 EasyTier，请使用应用内的引擎安装入口。许可文件见 LICENSE、THIRD_PARTY_NOTICES.md 和 licenses 目录。
登录前在线服务需管理员单独部署，只报告在线，详见 boot-presence/README.md。
SHA256SUMS.txt 列出包内各文件的 SHA-256 校验值。
"@
    [IO.File]::WriteAllText((Join-Path $packageDir 'README-使用说明.txt'), $readme, $utf8)

    $checksums = Get-ChildItem -LiteralPath $packageDir -File -Force -Recurse | Sort-Object FullName | ForEach-Object {
        $relative = $_.FullName.Substring($packageDir.Length + 1).Replace('\', '/')
        if ($relative -match '(^|/)(easytier(/|$)|easytier-[^/]*$|Packet\.dll$|WinDivert64\.sys$|wintun\.dll$)') {
            throw "External mesh component in unified package: $relative"
        }
        $hash = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        "$hash  $relative"
    }
    [IO.File]::WriteAllLines((Join-Path $packageDir 'SHA256SUMS.txt'), [string[]]$checksums, $utf8)

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::CreateFromDirectory($packageDir, $workZip)

    $stageInstalled = $false
    $zipInstalled = $false
    try {
        if (Test-Path -LiteralPath $stageDir) { Move-Item -LiteralPath $stageDir -Destination $previousStage }
        if (Test-Path -LiteralPath $zipPath) { Move-Item -LiteralPath $zipPath -Destination $previousZip }
        Move-Item -LiteralPath $packageDir -Destination $stageDir
        $stageInstalled = $true
        Move-Item -LiteralPath $workZip -Destination $zipPath
        $zipInstalled = $true
    } catch {
        $preserveWorkDir = $true
        if ($zipInstalled) { Move-Item -LiteralPath $zipPath -Destination $workZip }
        if ($stageInstalled) { Move-Item -LiteralPath $stageDir -Destination $packageDir }
        if (Test-Path -LiteralPath $previousStage) { Move-Item -LiteralPath $previousStage -Destination $stageDir }
        if (Test-Path -LiteralPath $previousZip) { Move-Item -LiteralPath $previousZip -Destination $zipPath }
        $preserveWorkDir = $false
        throw
    }

    $archiveHash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText((Join-Path $releaseDir 'SHA256SUMS.txt'), "$archiveHash  $packageName.zip", $utf8)
    Write-Host "Portable package: $zipPath"
    Write-Host "Checksums: $(Join-Path $stageDir 'SHA256SUMS.txt')"
} finally {
    $resolvedWork = (Resolve-Path -LiteralPath $workDir).Path
    if (-not $preserveWorkDir -and (Split-Path -Parent $resolvedWork) -eq $releaseDir -and
        (Split-Path -Leaf $resolvedWork) -match '^\.nexdesk-unified-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $resolvedWork -Recurse -Force
    }
}
