using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;

namespace NexDesk.Mesh.Core
{
    /// <summary>Resolved EasyTier binaries.</summary>
    public sealed record EasyTierBinaries(string Directory, string CorePath, string CliPath)
    {
        public bool HasWintun => File.Exists(Path.Combine(Directory, "wintun.dll"));
        public bool HasWinDivert => File.Exists(Path.Combine(Directory, "WinDivert64.sys"));
    }

    /// <summary>Finds a usable EasyTier distribution, downloading it on demand.</summary>
    public static class EasyTierLocator
    {
        public const string PinnedVersion = "v2.6.4";
        internal const string ArchiveSha256 = "27af91e270e554709b048bd32327fefd2dfce5062ae1e8701af7550c6f525f84";
        private const string ArchiveUrl = $"https://github.com/EasyTier/EasyTier/releases/download/{PinnedVersion}/easytier-windows-x86_64-{PinnedVersion}.zip";

        // Earlier clients downloaded an unpinned "latest" into the same directory.
        // Check the files used by the engine before probing or launching that copy.
        private static readonly Dictionary<string, string> RuntimeDigests = new(StringComparer.OrdinalIgnoreCase)
        {
            ["easytier-core.exe"] = "da7eb2d24b5416f3d3407636949e964a0750e3f9dc53a828cb6799a57ead445d",
            ["easytier-cli.exe"] = "d8783e851e944b44a9b71b39fd02f227ec0a2a82b3165c55ead5dd32dcde53a1",
            ["Packet.dll"] = "c7c03a87eac7243ccbe331554624b18803010b740e311fc8cfddb573096eacac",
            ["wintun.dll"] = "e5da8447dc2c320edc0fc52fa01885c103de8c118481f683643cacc3220dafce",
            ["WinDivert64.sys"] = "8da085332782708d8767bcace5327a6ec7283c17cfb85e40b03cd2323a90ddc2"
        };

        internal static bool MatchesPinnedRuntime(string directory)
        {
            try
            {
                if ((File.GetAttributes(directory) & FileAttributes.ReparsePoint) != 0) return false;
                using var sha = SHA256.Create();
                foreach (var pair in RuntimeDigests)
                {
                    string path = Path.Combine(directory, pair.Key);
                    if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0) return false;
                    using var file = File.OpenRead(path);
                    if (!Convert.ToHexString(sha.ComputeHash(file)).Equals(pair.Value, StringComparison.OrdinalIgnoreCase))
                        return false;
                }
                return true;
            }
            catch (IOException) { return false; }
            catch (UnauthorizedAccessException) { return false; }
        }

        public static string ManagedDirectory => Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "NexDesk", "easytier");

        public static IEnumerable<string> CandidateDirectories()
        {
            string? env = Environment.GetEnvironmentVariable("NEXDESK_EASYTIER_DIR");
            if (!string.IsNullOrWhiteSpace(env))
            {
                yield return env;
            }
            string? coreEnv = Environment.GetEnvironmentVariable("NEXDESK_EASYTIER_PATH");
            if (!string.IsNullOrWhiteSpace(coreEnv))
            {
                string? dir = Path.GetDirectoryName(coreEnv);
                if (dir != null)
                {
                    yield return dir;
                }
            }
            string baseDir = AppContext.BaseDirectory;
            yield return Path.Combine(baseDir, "easytier");
            yield return baseDir;
            yield return ManagedDirectory;

            // Development checkout: walk up to the repo and use vendor/easytier.
            var current = new DirectoryInfo(baseDir);
            for (int depth = 0; current != null && depth < 8; depth++, current = current.Parent)
            {
                yield return Path.Combine(current.FullName, "vendor", "easytier", "easytier-windows-x86_64");
            }
            yield return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "EasyTier");
        }

        public static EasyTierBinaries? Find()
        {
            foreach (string dir in CandidateDirectories())
            {
                try
                {
                    string core = Path.Combine(dir, "easytier-core.exe");
                    string cli = Path.Combine(dir, "easytier-cli.exe");
                    if (File.Exists(core) && File.Exists(cli))
                    {
                        if (Path.TrimEndingDirectorySeparator(Path.GetFullPath(dir)).Equals(
                                ManagedDirectory, StringComparison.OrdinalIgnoreCase) && !MatchesPinnedRuntime(dir))
                            continue;
                        return new EasyTierBinaries(Path.GetFullPath(dir), core, cli);
                    }
                }
                catch
                {
                    // Ignore malformed candidates.
                }
            }
            return null;
        }

        public static async Task<string> ReadVersionAsync(EasyTierBinaries binaries)
        {
            try
            {
                var info = new ProcessStartInfo(binaries.CorePath, "--version")
                {
                    CreateNoWindow = true,
                    UseShellExecute = false,
                    RedirectStandardOutput = true,
                };
                using var process = Process.Start(info)!;
                string output = await process.StandardOutput.ReadToEndAsync().ConfigureAwait(false);
                await process.WaitForExitAsync().ConfigureAwait(false);
                return output.Trim().Replace("easytier-core", string.Empty).Trim();
            }
            catch (Exception error)
            {
                return "未知 (" + error.Message + ")";
            }
        }

        public static async Task<EasyTierBinaries> DownloadAsync(IProgress<string> progress, CancellationToken cancellationToken)
        {
            using var http = new HttpClient();
            http.DefaultRequestHeaders.UserAgent.ParseAdd("NexDesk-Mesh/0.3.1");
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
            timeout.CancelAfter(TimeSpan.FromMinutes(5));
            await InstallAsync(http, ManagedDirectory, ArchiveSha256, progress, timeout.Token).ConfigureAwait(false);
            var binaries = Find() ?? throw new InvalidOperationException("安装后未找到 EasyTier");
            progress.Report($"EasyTier 已就绪：{binaries.Directory}");
            return binaries;
        }

        internal static async Task InstallAsync(HttpClient http, string target, string expectedHash,
            IProgress<string> progress, CancellationToken cancellationToken)
        {
            string staging = target + ".staging-" + Guid.NewGuid().ToString("N");
            Directory.CreateDirectory(staging);
            try
            {
                progress.Report($"正在从 GitHub 下载 EasyTier {PinnedVersion}…");
                using var response = await http.GetAsync(ArchiveUrl, HttpCompletionOption.ResponseHeadersRead, cancellationToken).ConfigureAwait(false);
                response.EnsureSuccessStatusCode();
                long total = response.Content.Headers.ContentLength ?? 0;
                await using (var output = new FileStream(staging + ".zip", FileMode.CreateNew, FileAccess.ReadWrite,
                    FileShare.None, 81920, FileOptions.Asynchronous | FileOptions.DeleteOnClose))
                {
                    await using (var input = await response.Content.ReadAsStreamAsync(cancellationToken).ConfigureAwait(false))
                    {
                        var buffer = new byte[81920];
                        long received = 0;
                        int read;
                        var lastReport = Stopwatch.StartNew();
                        while ((read = await input.ReadAsync(buffer, cancellationToken).ConfigureAwait(false)) > 0)
                        {
                            if (received + read > 128L * 1024 * 1024)
                                throw new InvalidDataException("EasyTier 压缩包超过大小限制");
                            await output.WriteAsync(buffer.AsMemory(0, read), cancellationToken).ConfigureAwait(false);
                            received += read;
                            if (lastReport.ElapsedMilliseconds > 300)
                            {
                                lastReport.Restart();
                                progress.Report(total > 0
                                    ? $"正在下载 EasyTier {PinnedVersion}：{received * 100 / total}%（{received / 1048576.0:F1}/{total / 1048576.0:F1} MB）"
                                    : $"正在下载 EasyTier {PinnedVersion}：{received / 1048576.0:F1} MB");
                            }
                        }
                    }

                    progress.Report("正在校验 EasyTier SHA-256…");
                    output.Position = 0;
                    using var sha = SHA256.Create();
                    var digest = await sha.ComputeHashAsync(output, cancellationToken).ConfigureAwait(false);
                    if (!Convert.ToHexString(digest).Equals(expectedHash, StringComparison.OrdinalIgnoreCase))
                        throw new InvalidDataException("EasyTier SHA-256 校验失败，已放弃安装");

                    output.Position = 0;
                    using var archive = new ZipArchive(output, ZipArchiveMode.Read, leaveOpen: true);
                    foreach (var entry in archive.Entries)
                    {
                        cancellationToken.ThrowIfCancellationRequested();
                        if (entry.Name.Length != 0)
                            entry.ExtractToFile(Path.Combine(staging, entry.Name));
                    }
                }
                foreach (string name in RuntimeDigests.Keys)
                {
                    var file = new FileInfo(Path.Combine(staging, name));
                    if (!file.Exists || file.Length == 0)
                        throw new InvalidDataException($"EasyTier 压缩包缺少有效的 {name}");
                }

                if (expectedHash == ArchiveSha256 && !MatchesPinnedRuntime(staging))
                    throw new InvalidDataException("EasyTier 运行文件与官方发行版不符");
                cancellationToken.ThrowIfCancellationRequested();
                // Keep previous files (including user additions) outside the discovery path.
                string backup = target + ".previous-" + Guid.NewGuid().ToString("N");
                bool replacing = Directory.Exists(target);
                if (replacing) Directory.Move(target, backup);
                try
                {
                    Directory.Move(staging, target);
                }
                catch
                {
                    if (replacing) Directory.Move(backup, target);
                    throw;
                }
            }
            finally
            {
                if (Directory.Exists(staging)) Directory.Delete(staging, recursive: true);
            }
        }
    }
}
