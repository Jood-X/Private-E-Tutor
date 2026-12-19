using System.ComponentModel.DataAnnotations;
using System.Net.Sockets;
using System.Text;
using ETutor.Application.Abstractions;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

namespace ETutor.Infrastructure.Files;

public sealed class FileScanningOptions
{
    public const string SectionName = "FileScanning";
    public const string TestSignaturesMode = "TestSignatures";
    public const string ClamAvMode = "ClamAv";

    /// <summary>"TestSignatures" (development: recognises only the EICAR test file) or "ClamAv".</summary>
    [Required]
    [RegularExpression("^(TestSignatures|ClamAv)$")]
    public string Mode { get; init; } = TestSignaturesMode;

    public string Host { get; init; } = "localhost";

    [Range(1, 65535)]
    public int Port { get; init; } = 3310;

    [Range(1, 300)]
    public int TimeoutSeconds { get; init; } = 30;
}

/// <summary>
/// Development and test scanner: flags the standard EICAR anti-virus test file and nothing else, so the
/// "infected upload" path can be exercised without a real scanner. Never used in production (startup check).
/// </summary>
internal sealed class TestSignatureFileScanner : IFileScanner
{
    private static readonly byte[] Eicar = Encoding.ASCII.GetBytes("EICAR-STANDARD-ANTIVIRUS-TEST-FILE");

    public string Name => "test-signatures";

    public Task<FileScanVerdict> ScanAsync(ReadOnlyMemory<byte> content, CancellationToken cancellationToken) =>
        Task.FromResult(content.Span.IndexOf(Eicar) >= 0 ? FileScanVerdict.Infected : FileScanVerdict.Clean);
}

/// <summary>
/// Scans with a ClamAV daemon (clamd) over TCP using the INSTREAM command: the bytes are sent in
/// length-prefixed chunks and clamd answers "stream: OK" or "stream: &lt;name&gt; FOUND".
/// Any other answer, a timeout or a connection error is <see cref="FileScanVerdict.Unavailable"/>.
/// </summary>
internal sealed partial class ClamAvFileScanner(IOptions<FileScanningOptions> options, ILogger<ClamAvFileScanner> logger)
    : IFileScanner
{
    private const int ChunkSize = 64 * 1024;

    public string Name => "clamav";

    public async Task<FileScanVerdict> ScanAsync(ReadOnlyMemory<byte> content, CancellationToken cancellationToken)
    {
        var settings = options.Value;
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(TimeSpan.FromSeconds(settings.TimeoutSeconds));
        try
        {
            using var client = new TcpClient();
            await client.ConnectAsync(settings.Host, settings.Port, timeout.Token);
            await using var stream = client.GetStream();

            await stream.WriteAsync("zINSTREAM\0"u8.ToArray(), timeout.Token);
            var length = new byte[4];
            for (var offset = 0; offset < content.Length; offset += ChunkSize)
            {
                var chunk = content.Slice(offset, Math.Min(ChunkSize, content.Length - offset));
                System.Buffers.Binary.BinaryPrimitives.WriteInt32BigEndian(length, chunk.Length);
                await stream.WriteAsync(length, timeout.Token);
                await stream.WriteAsync(chunk, timeout.Token);
            }

            System.Buffers.Binary.BinaryPrimitives.WriteInt32BigEndian(length, 0);
            await stream.WriteAsync(length, timeout.Token);

            var reply = await ReadReplyAsync(stream, timeout.Token);
            return Interpret(reply, logger);
        }
        catch (Exception exception) when (exception is SocketException or IOException
                                              || (exception is OperationCanceledException && !cancellationToken.IsCancellationRequested))
        {
            LogUnavailable(logger, exception);
            return FileScanVerdict.Unavailable;
        }
    }

    /// <summary>Reads the null-terminated reply (bounded, so a misbehaving server can't exhaust memory).</summary>
    private static async Task<string> ReadReplyAsync(NetworkStream stream, CancellationToken cancellationToken)
    {
        var buffer = new byte[1024];
        var total = 0;
        while (total < buffer.Length)
        {
            var read = await stream.ReadAsync(buffer.AsMemory(total), cancellationToken);
            if (read == 0)
            {
                break;
            }

            total += read;
            if (Array.IndexOf(buffer, (byte)0, 0, total) >= 0)
            {
                break;
            }
        }

        return Encoding.ASCII.GetString(buffer, 0, total).TrimEnd('\0', '\n', '\r');
    }

    internal static FileScanVerdict Interpret(string reply, ILogger logger)
    {
        if (reply.EndsWith(" OK", StringComparison.Ordinal))
        {
            return FileScanVerdict.Clean;
        }

        if (reply.EndsWith(" FOUND", StringComparison.Ordinal))
        {
            return FileScanVerdict.Infected;
        }

        LogUnexpectedReply(logger, reply.Length > 200 ? reply[..200] : reply);
        return FileScanVerdict.Unavailable;
    }

    [LoggerMessage(EventId = 6001, EventName = "files.scanner.unavailable", Level = LogLevel.Error,
        Message = "The ClamAV scanner could not be reached")]
    private static partial void LogUnavailable(ILogger logger, Exception exception);

    [LoggerMessage(EventId = 6002, EventName = "files.scanner.unexpected_reply", Level = LogLevel.Error,
        Message = "The ClamAV scanner gave an unexpected reply: {Reply}")]
    private static partial void LogUnexpectedReply(ILogger logger, string reply);
}
