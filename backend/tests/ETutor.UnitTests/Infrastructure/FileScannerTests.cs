using System.Buffers.Binary;
using System.Net;
using System.Net.Sockets;
using System.Text;
using ETutor.Application.Abstractions;
using ETutor.Application.Files;
using ETutor.Domain.Files;
using ETutor.Infrastructure.Files;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;

namespace ETutor.UnitTests.Infrastructure;

public sealed class FileScannerTests
{
    private static readonly byte[] Eicar =
        Encoding.ASCII.GetBytes(@"X5O!P%@AP[4\PZX54(P^)7CC)7}$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*");

    /// <summary>A minimal clamd stand-in: reads one INSTREAM request and answers with <paramref name="reply"/>.</summary>
    private static async Task<(ClamAvFileScanner Scanner, Task<byte[]> Received)> FakeClamdAsync(string? reply)
    {
        var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        var port = ((IPEndPoint)listener.LocalEndpoint).Port;
        var received = Task.Run(async () =>
        {
            using var _ = listener.Server;
            using var client = await listener.AcceptTcpClientAsync();
            await using var stream = client.GetStream();
            var command = new byte[10];
            await stream.ReadExactlyAsync(command);
            Assert.Equal("zINSTREAM\0", Encoding.ASCII.GetString(command));
            using var body = new MemoryStream();
            var length = new byte[4];
            while (true)
            {
                await stream.ReadExactlyAsync(length);
                var size = BinaryPrimitives.ReadInt32BigEndian(length);
                if (size == 0)
                {
                    break;
                }

                var chunk = new byte[size];
                await stream.ReadExactlyAsync(chunk);
                body.Write(chunk);
            }

            if (reply is not null)
            {
                await stream.WriteAsync(Encoding.ASCII.GetBytes(reply + "\0"));
            }

            listener.Stop();
            return body.ToArray();
        });

        var options = Options.Create(new FileScanningOptions { Mode = "ClamAv", Host = "127.0.0.1", Port = port, TimeoutSeconds = 5 });
        return (new ClamAvFileScanner(options, NullLogger<ClamAvFileScanner>.Instance), received);
    }

    [Fact]
    public async Task ClamAv_SendsTheBytesInChunks_AndReadsAClean()
    {
        var content = new byte[150_000];
        Random.Shared.NextBytes(content);
        var (scanner, received) = await FakeClamdAsync("stream: OK");

        var verdict = await scanner.ScanAsync(content, CancellationToken.None);

        Assert.Equal(FileScanVerdict.Clean, verdict);
        Assert.Equal(content, await received);
    }

    [Fact]
    public async Task ClamAv_ReadsAFoundAsInfected()
    {
        var (scanner, _) = await FakeClamdAsync("stream: Eicar-Test-Signature FOUND");

        Assert.Equal(FileScanVerdict.Infected, await scanner.ScanAsync(Eicar, CancellationToken.None));
    }

    [Theory]
    [InlineData("INSTREAM size limit exceeded. ERROR")]
    [InlineData(null)]
    public async Task ClamAv_UnexpectedOrMissingReply_IsUnavailable(string? reply)
    {
        var (scanner, _) = await FakeClamdAsync(reply);

        Assert.Equal(FileScanVerdict.Unavailable, await scanner.ScanAsync(Eicar, CancellationToken.None));
    }

    [Fact]
    public async Task ClamAv_NoServer_IsUnavailable()
    {
        var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        var port = ((IPEndPoint)listener.LocalEndpoint).Port;
        listener.Stop();
        var options = Options.Create(new FileScanningOptions { Mode = "ClamAv", Host = "127.0.0.1", Port = port, TimeoutSeconds = 2 });

        var verdict = await new ClamAvFileScanner(options, NullLogger<ClamAvFileScanner>.Instance).ScanAsync(Eicar, CancellationToken.None);

        Assert.Equal(FileScanVerdict.Unavailable, verdict);
    }

    [Fact]
    public async Task TestSignatures_FlagOnlyTheEicarFile()
    {
        var scanner = new TestSignatureFileScanner();

        Assert.Equal(FileScanVerdict.Infected, await scanner.ScanAsync(Eicar, CancellationToken.None));
        Assert.Equal(FileScanVerdict.Clean, await scanner.ScanAsync("%PDF-1.4 notes"u8.ToArray(), CancellationToken.None));
    }

    private sealed class FixedScanner(FileScanVerdict verdict) : IFileScanner
    {
        public string Name => "fixed";

        public Task<FileScanVerdict> ScanAsync(ReadOnlyMemory<byte> content, CancellationToken cancellationToken) => Task.FromResult(verdict);
    }

    [Theory]
    [InlineData(FileScanVerdict.Clean, null)]
    [InlineData(FileScanVerdict.Infected, "file.infected")]
    [InlineData(FileScanVerdict.Unavailable, "file.scan_unavailable")]
    public async Task SafetyCheck_FailsClosed(FileScanVerdict verdict, string? expectedCode)
    {
        var check = new FileSafetyCheck(new FixedScanner(verdict), NullLogger<FileSafetyCheck>.Instance);

        var error = await check.CheckAsync([1, 2, 3], Guid.NewGuid(), FilePurpose.LessonDocument, CancellationToken.None);

        Assert.Equal(expectedCode, error?.Code);
    }
}
