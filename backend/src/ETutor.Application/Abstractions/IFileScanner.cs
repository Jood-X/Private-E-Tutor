namespace ETutor.Application.Abstractions;

public enum FileScanVerdict
{
    Clean = 1,
    Infected = 2,

    /// <summary>The scanner could not be reached or gave no answer; uploads are refused (fail closed).</summary>
    Unavailable = 3,
}

/// <summary>
/// Checks uploaded bytes for malware before they are stored (known limitation L12). Production uses ClamAV;
/// development and tests use a scanner that only recognises the standard EICAR test file.
/// </summary>
public interface IFileScanner
{
    /// <summary>Short name logged with each verdict (e.g. "clamav").</summary>
    string Name { get; }

    Task<FileScanVerdict> ScanAsync(ReadOnlyMemory<byte> content, CancellationToken cancellationToken);
}
