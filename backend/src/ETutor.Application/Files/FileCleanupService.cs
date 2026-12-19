using ETutor.Application.Abstractions;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;

namespace ETutor.Application.Files;

public sealed record FileCleanupResult(int OrphanFiles, int StrayObjects);

/// <summary>
/// Removes uploaded files nothing uses any more (known limitation L12):
/// (1) file rows no lesson resource or submission points to, e.g. after a unit with documents was deleted,
/// with their bytes; (2) stored bytes without a file row, e.g. after a failed upload.
/// Both wait <see cref="Grace"/>, so an upload still in progress is never touched.
/// </summary>
public sealed partial class FileCleanupService(IAppDbContext db, IFileStorage storage, IClock clock, ILogger<FileCleanupService> logger)
{
    public static readonly TimeSpan Grace = TimeSpan.FromDays(1);
    private const int BatchSize = 200;

    public async Task<FileCleanupResult> RunAsync(CancellationToken cancellationToken)
    {
        var cutoff = clock.UtcNow - Grace;
        var orphans = 0;
        while (true)
        {
            var batch = await db.StoredFiles.AsNoTracking()
                .Where(file => file.CreatedAtUtc < cutoff
                               && file.StorageProvider == storage.ProviderName
                               && !db.LessonResources.Any(resource => resource.FileId == file.Id)
                               && !db.SubmissionFiles.Any(link => link.FileId == file.Id))
                .OrderBy(file => file.CreatedAtUtc)
                .Select(file => new { file.Id, file.StorageKey })
                .Take(BatchSize)
                .ToListAsync(cancellationToken);
            foreach (var file in batch)
            {
                // Row first: if deleting the bytes then fails, step (2) of a later run removes them.
                await db.StoredFiles.Where(item => item.Id == file.Id).ExecuteDeleteAsync(cancellationToken);
                await storage.DeleteAsync(file.StorageKey, cancellationToken);
            }

            orphans += batch.Count;
            if (batch.Count < BatchSize)
            {
                break;
            }
        }

        var strays = 0;
        var candidates = new List<string>(BatchSize);
        await foreach (var stored in storage.ListAsync(cancellationToken))
        {
            if (stored.LastModifiedUtc >= cutoff)
            {
                continue;
            }

            candidates.Add(stored.Key);
            if (candidates.Count == BatchSize)
            {
                strays += await DeleteStraysAsync(candidates, cancellationToken);
                candidates.Clear();
            }
        }

        strays += await DeleteStraysAsync(candidates, cancellationToken);
        LogCleaned(logger, orphans, strays);
        return new FileCleanupResult(orphans, strays);
    }

    private async Task<int> DeleteStraysAsync(List<string> keys, CancellationToken cancellationToken)
    {
        if (keys.Count == 0)
        {
            return 0;
        }

        var known = await db.StoredFiles.AsNoTracking()
            .Where(file => file.StorageProvider == storage.ProviderName && keys.Contains(file.StorageKey))
            .Select(file => file.StorageKey)
            .ToListAsync(cancellationToken);
        var strays = keys.Except(known, StringComparer.Ordinal).ToList();
        foreach (var key in strays)
        {
            await storage.DeleteAsync(key, cancellationToken);
        }

        return strays.Count;
    }

    [LoggerMessage(EventId = 6003, EventName = "files.cleanup.completed", Level = LogLevel.Information,
        Message = "File cleanup removed {OrphanFiles} unused files and {StrayObjects} stray stored objects")]
    private static partial void LogCleaned(ILogger logger, int orphanFiles, int strayObjects);
}
