using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using ETutor.Domain.Files;
using Microsoft.Extensions.Logging;

namespace ETutor.Application.Files;

/// <summary>
/// Malware check every upload passes before its bytes are stored. Fails closed: when the scanner can't
/// answer, the upload is refused with 503 <c>file.scan_unavailable</c> and the user can try again.
/// </summary>
public sealed partial class FileSafetyCheck(IFileScanner scanner, ILogger<FileSafetyCheck> logger)
{
    /// <returns>Null when the file is clean; otherwise the error to return.</returns>
    public async Task<Error?> CheckAsync(byte[] content, Guid userId, FilePurpose purpose, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(content);
        var verdict = await scanner.ScanAsync(content, cancellationToken);
        switch (verdict)
        {
            case FileScanVerdict.Clean:
                return null;
            case FileScanVerdict.Infected:
                LogInfected(logger, userId, purpose, scanner.Name);
                return Error.Validation(ErrorCodes.Files.Infected, "This file looks unsafe, so it was not uploaded.", "file");
            default:
                return Error.Unavailable(ErrorCodes.Files.ScanUnavailable, "Files can't be checked right now. Try again in a few minutes.");
        }
    }

    [LoggerMessage(EventId = 6000, EventName = "files.upload.infected", Level = LogLevel.Warning,
        Message = "Refused an infected {Purpose} upload from user {UserId} (scanner {Scanner})")]
    private static partial void LogInfected(ILogger logger, Guid userId, FilePurpose purpose, string scanner);
}
