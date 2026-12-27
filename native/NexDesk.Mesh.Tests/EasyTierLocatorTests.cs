using System.IO.Compression;
using System.Net;
using System.Security.Cryptography;
using NexDesk.Mesh.Core;
using Xunit;

namespace NexDesk.Mesh.Tests;

public sealed class EasyTierLocatorTests : IDisposable
{
    private readonly string root = Path.Combine(AppContext.BaseDirectory, Guid.NewGuid().ToString("N"));
    private string Target => Path.Combine(root, "easytier");

    private sealed class Release : HttpMessageHandler
    {
        private readonly byte[] bytes;
        public Release(byte[] bytes) => this.bytes = bytes;

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
        {
            Assert.Equal("https://github.com/EasyTier/EasyTier/releases/download/v2.6.4/easytier-windows-x86_64-v2.6.4.zip",
                request.RequestUri!.AbsoluteUri);
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(bytes) });
        }
    }

    private static byte[] Archive(bool complete = true)
    {
        using var stream = new MemoryStream();
        using (var zip = new ZipArchive(stream, ZipArchiveMode.Create, true))
        {
            foreach (var name in new[] { "easytier-core.exe", "easytier-cli.exe", "wintun.dll", "WinDivert64.sys", "Packet.dll" })
            {
                if (!complete && name == "easytier-cli.exe") continue;
                using var entry = zip.CreateEntry("easytier-windows-x86_64/" + name).Open();
                entry.WriteByte(42);
            }
        }
        return stream.ToArray();
    }

    private async Task Install(byte[] bytes, string? hash = null, CancellationToken token = default)
    {
        using var http = new HttpClient(new Release(bytes));
        await EasyTierLocator.InstallAsync(http, Target, hash ?? Convert.ToHexString(SHA256.HashData(bytes)),
            new Progress<string>(), token);
    }

    [Fact]
    public async Task WrongDigestRejectsEvenACompleteArchive()
    {
        Assert.Equal("27af91e270e554709b048bd32327fefd2dfce5062ae1e8701af7550c6f525f84", EasyTierLocator.ArchiveSha256);
        var error = await Assert.ThrowsAsync<InvalidDataException>(() => Install(Archive(), EasyTierLocator.ArchiveSha256));
        Assert.Contains("SHA-256", error.Message);
        Assert.Empty(Directory.GetFileSystemEntries(root));
    }

    [Fact]
    public async Task FailedRepairAndCancellationKeepPreviousFiles()
    {
        Directory.CreateDirectory(Target);
        string core = Path.Combine(Target, "easytier-core.exe");
        File.WriteAllText(core, "original");
        await Assert.ThrowsAsync<InvalidDataException>(() => Install(Archive(false)));
        await Assert.ThrowsAsync<InvalidDataException>(() => Install(new byte[] { 0 }));
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => Install(Archive(), token: new CancellationToken(true)));
        Assert.Equal("original", File.ReadAllText(core));
        Assert.Single(Directory.GetFileSystemEntries(root));
        Assert.Single(Directory.GetFiles(Target));
    }

    [Fact]
    public async Task OldUnverifiedInstallIsNotUsedAndIsLeftIntact()
    {
        await Install(Archive());
        Assert.False(EasyTierLocator.MatchesPinnedRuntime(Target));
        Assert.Equal(5, Directory.GetFiles(Target).Length);
    }

    [Fact]
    public async Task VerifiedReleasePublishesTheWholeEngine()
    {
        await Install(Archive());
        Assert.Equal(5, Directory.GetFiles(Target).Length);
        Assert.Single(Directory.GetFileSystemEntries(root));
        await Install(Archive());
        Assert.Equal(5, Directory.GetFiles(Target).Length);
        Assert.Single(Directory.GetDirectories(root, "easytier.previous-*"));
    }

    public void Dispose()
    {
        if (Directory.Exists(root)) Directory.Delete(root, true);
    }
}
