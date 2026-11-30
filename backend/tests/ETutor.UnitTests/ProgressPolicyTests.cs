using ETutor.Domain.Progress;

namespace ETutor.UnitTests;

public sealed class ProgressPolicyTests
{
    [Theory]
    [InlineData(0, 0)]
    [InlineData(5, 1)]
    [InlineData(6, 2)]
    [InlineData(7200, 1440)] // a 2-hour video: 1440 bits = 180 bytes
    public void BucketsCoverTheWholeVideo(int duration, int buckets) => Assert.Equal(buckets, ProgressPolicy.BucketCount(duration));

    [Fact]
    public void RewatchingTheSameSegment_DoesNotInflateCoverage()
    {
        var bitmap = ProgressPolicy.MarkWatched(null, 100, 0, 50);
        var again = ProgressPolicy.MarkWatched(bitmap, 100, 0, 50);

        Assert.Equal(50m, ProgressPolicy.Coverage(again, 100));
    }

    [Fact]
    public void OverlappingAndSeparateSegments_MergeToUniqueCoverage()
    {
        var bitmap = ProgressPolicy.MarkWatched(null, 100, 0, 30);
        bitmap = ProgressPolicy.MarkWatched(bitmap, 100, 20, 60);
        bitmap = ProgressPolicy.MarkWatched(bitmap, 100, 80, 100);

        Assert.Equal(80m, ProgressPolicy.Coverage(bitmap, 100));
    }

    [Fact]
    public void OnlyFullyWatchedBucketsCount()
    {
        // 3 s–12 s fully covers only the 5–10 s bucket.
        Assert.Equal(5m, ProgressPolicy.Coverage(ProgressPolicy.MarkWatched(null, 100, 3, 12), 100));
    }

    [Fact]
    public void ReachingTheEnd_CoversAShortLastBucket()
    {
        // 102 s video: 21 buckets, the last one is 2 s long.
        var bitmap = ProgressPolicy.MarkWatched(null, 102, 0, 102);

        Assert.Equal(100m, ProgressPolicy.Coverage(bitmap, 102));
    }

    [Fact]
    public void SegmentsOutsideTheVideo_AreClamped()
    {
        var bitmap = ProgressPolicy.MarkWatched(null, 60, -30, 500);

        Assert.Equal(100m, ProgressPolicy.Coverage(bitmap, 60));
        Assert.Equal(2, bitmap.Length); // 12 buckets
    }

    [Theory]
    [InlineData(89.99, false)]
    [InlineData(90, true)]
    [InlineData(100, true)]
    public void VideoCompletesAtNinetyPercent(decimal coverage, bool complete) =>
        Assert.Equal(complete, ProgressPolicy.IsVideoComplete(coverage));

    [Theory]
    [InlineData(2, 1, false, false)]
    [InlineData(2, 2, false, true)]
    [InlineData(0, 0, false, false)] // notes-only lesson: opening isn't enough
    [InlineData(0, 0, true, true)]   // ... marking it done is
    public void LessonCompletesWhenRequiredResourcesAreDone(int required, int done, bool markedDone, bool complete) =>
        Assert.Equal(complete, ProgressPolicy.IsLessonComplete(required, done, markedDone));
}
