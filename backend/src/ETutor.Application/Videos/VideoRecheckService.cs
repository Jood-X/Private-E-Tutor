using ETutor.Application.Abstractions;
using ETutor.Domain.Content;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;

namespace ETutor.Application.Videos;

public sealed record VideoRecheckResult(int Checked, int BecameUnavailable, int BecameAvailable);

/// <summary>
/// Re-checks linked videos with the provider once a day (known limitation L15), so a video deleted, made private
/// or with embedding turned off shows as unavailable to teachers and students, and comes back when it is fixed.
/// Checks the least recently checked videos first, a bounded batch per run. Stops at the first provider outage
/// and leaves the rest for the next run.
/// </summary>
public sealed partial class VideoRecheckService(IAppDbContext db, IVideoProvider provider, IClock clock, ILogger<VideoRecheckService> logger)
{
    public static readonly TimeSpan RecheckAfter = TimeSpan.FromHours(24);
    public const int BatchSize = 200;

    public async Task<VideoRecheckResult> RunAsync(CancellationToken cancellationToken)
    {
        var now = clock.UtcNow;
        var due = await db.VideoAssets
            .Where(asset => asset.Provider == provider.Name && asset.LastSyncedAtUtc < now - RecheckAfter)
            .OrderBy(asset => asset.LastSyncedAtUtc)
            .Take(BatchSize)
            .ToListAsync(cancellationToken);

        int checkedCount = 0, lost = 0, back = 0;
        foreach (var asset in due)
        {
            var lookup = await provider.LookupAsync(asset.ProviderAssetId, cancellationToken);
            if (lookup.Status == VideoLookupStatus.ProviderUnavailable)
            {
                LogProviderUnavailable(logger, asset.Id);
                break;
            }

            var wasReady = asset.Status == VideoStatus.Ready;
            switch (lookup.Status)
            {
                case VideoLookupStatus.Found:
                    asset.Status = VideoStatus.Ready;
                    asset.IsEmbeddable = true;
                    asset.DurationSeconds = lookup.Metadata?.DurationSeconds ?? asset.DurationSeconds;
                    asset.ThumbnailUrl = lookup.Metadata?.ThumbnailUrl ?? asset.ThumbnailUrl;
                    break;
                case VideoLookupStatus.NotEmbeddable:
                    asset.Status = VideoStatus.Unavailable;
                    asset.IsEmbeddable = false;
                    break;
                default:
                    asset.Status = VideoStatus.Unavailable;
                    break;
            }

            asset.LastSyncedAtUtc = now;
            checkedCount++;
            if (wasReady && asset.Status != VideoStatus.Ready)
            {
                lost++;
            }
            else if (!wasReady && asset.Status == VideoStatus.Ready)
            {
                back++;
            }
        }

        await db.SaveChangesAsync(cancellationToken);
        LogChecked(logger, checkedCount, lost, back);
        return new VideoRecheckResult(checkedCount, lost, back);
    }

    [LoggerMessage(EventId = 4020, EventName = "video.recheck.completed", Level = LogLevel.Information,
        Message = "Re-checked {Checked} videos: {Lost} became unavailable, {Back} available again")]
    private static partial void LogChecked(ILogger logger, int @checked, int lost, int back);

    [LoggerMessage(EventId = 4021, EventName = "video.recheck.provider_unavailable", Level = LogLevel.Warning,
        Message = "Video provider unavailable while re-checking asset {AssetId}; the rest waits for the next run")]
    private static partial void LogProviderUnavailable(ILogger logger, Guid assetId);
}
