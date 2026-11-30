namespace ETutor.Domain.Progress;

public enum LessonProgressStatus : byte
{
    InProgress = 1,
    Completed = 2,
}

/// <summary>A student's progress in one lesson of an enrollment. Opening a lesson starts it; it never completes by opening.</summary>
public sealed class LessonProgress
{
    public Guid EnrollmentId { get; set; }

    public Guid LessonId { get; set; }

    public LessonProgressStatus Status { get; set; } = LessonProgressStatus.InProgress;

    public DateTime FirstOpenedAtUtc { get; set; }

    public DateTime LastActivityAtUtc { get; set; }

    public DateTime? CompletedAtUtc { get; set; }
}

/// <summary>
/// A student's progress on one resource. Videos keep a bitmap of watched 5-second buckets (so re-watching or seeking
/// can't inflate coverage) and the last position; documents and links complete when the student marks them done.
/// </summary>
public sealed class ResourceProgress
{
    public Guid EnrollmentId { get; set; }

    public Guid ResourceId { get; set; }

    public int VideoPositionSeconds { get; set; }

    public byte[]? WatchedBitmap { get; set; }

    public decimal CoveragePercent { get; set; }

    public DateTime LastActivityAtUtc { get; set; }

    public DateTime? CompletedAtUtc { get; set; }
}

/// <summary>One row per enrollment per active day (in the student's time zone): bounded data for trend charts.</summary>
public sealed class EnrollmentDailyActivity
{
    public Guid EnrollmentId { get; set; }

    public DateOnly ActivityDate { get; set; }

    /// <summary>Learning time recorded that day (video watched). Seconds, so short reports don't round away.</summary>
    public int ActiveSeconds { get; set; }

    public short LessonsCompleted { get; set; }

    public short AttemptsSubmitted { get; set; }
}

/// <summary>How progress is measured (database design section 9). Pure and unit-tested.</summary>
public static class ProgressPolicy
{
    /// <summary>Each bit of the watched bitmap covers this many seconds.</summary>
    public const int BucketSeconds = 5;

    /// <summary>A video counts as watched at this share of unique coverage.</summary>
    public const decimal VideoCompletePercent = 90m;

    /// <summary>Longest video we track (12 h); longer durations are refused as implausible.</summary>
    public const int MaxDurationSeconds = 12 * 60 * 60;

    public static int BucketCount(int durationSeconds) => (durationSeconds + BucketSeconds - 1) / BucketSeconds;

    /// <summary>
    /// Marks the buckets a watched segment covers. Only buckets fully inside the segment count, so a two-second glimpse
    /// at a bucket edge doesn't credit five seconds. Returns the merged bitmap (the input is not changed).
    /// </summary>
    public static byte[] MarkWatched(byte[]? bitmap, int durationSeconds, int fromSeconds, int toSeconds)
    {
        var buckets = BucketCount(durationSeconds);
        var result = new byte[(buckets + 7) / 8];
        if (bitmap is not null)
        {
            Array.Copy(bitmap, result, Math.Min(bitmap.Length, result.Length));
        }

        var from = Math.Clamp(fromSeconds, 0, durationSeconds);
        var to = Math.Clamp(toSeconds, 0, durationSeconds);
        var first = (from + BucketSeconds - 1) / BucketSeconds;
        // The last bucket of a video may be shorter than five seconds: reaching the end of the video covers it.
        var endExclusive = to >= durationSeconds ? buckets : to / BucketSeconds;
        for (var bucket = first; bucket < endExclusive; bucket++)
        {
            result[bucket / 8] |= (byte)(1 << (bucket % 8));
        }

        return result;
    }

    /// <summary>Unique share of the video watched, 0–100 with two decimals.</summary>
    public static decimal Coverage(byte[]? bitmap, int durationSeconds)
    {
        var buckets = BucketCount(durationSeconds);
        if (bitmap is null || buckets == 0)
        {
            return 0m;
        }

        var watched = 0;
        for (var bucket = 0; bucket < buckets && bucket / 8 < bitmap.Length; bucket++)
        {
            if ((bitmap[bucket / 8] & (1 << (bucket % 8))) != 0)
            {
                watched++;
            }
        }

        return Math.Round(watched * 100m / buckets, 2);
    }

    public static bool IsVideoComplete(decimal coveragePercent) => coveragePercent >= VideoCompletePercent;

    /// <summary>
    /// A lesson is complete when every required resource is complete. A lesson with no required resources (notes
    /// only) completes when the student marks it done.
    /// </summary>
    public static bool IsLessonComplete(int requiredResources, int requiredCompleted, bool markedDone) =>
        requiredResources == 0 ? markedDone : requiredCompleted >= requiredResources;
}
