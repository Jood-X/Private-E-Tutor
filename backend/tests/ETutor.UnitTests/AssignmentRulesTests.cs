using System.Text;
using ETutor.Domain.Assessments;
using ETutor.Domain.Content;

namespace ETutor.UnitTests;

public sealed class AssignmentRulesTests
{
    private static readonly DateTime Due = new(2026, 12, 10, 18, 0, 0, DateTimeKind.Utc);

    [Fact]
    public void FileType_ComesFromTheFirstBytes()
    {
        Assert.Equal(("application/pdf", ".pdf"), AssignmentRules.DetectFileType(Encoding.ASCII.GetBytes("%PDF-1.7 ...")));
        Assert.Equal(("image/png", ".png"), AssignmentRules.DetectFileType([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1]));
        Assert.Equal(("image/jpeg", ".jpg"), AssignmentRules.DetectFileType([0xFF, 0xD8, 0xFF, 0xE0]));
        Assert.Null(AssignmentRules.DetectFileType(Encoding.ASCII.GetBytes("MZ\x90")));
        Assert.Null(AssignmentRules.DetectFileType(Encoding.ASCII.GetBytes("%PD")));
        Assert.Null(AssignmentRules.DetectFileType([]));
    }

    [Fact]
    public void Work_IsAcceptedOncePublishedAndAvailable_EvenAfterTheDueDate()
    {
        Assert.True(AssignmentRules.AcceptsWork(ContentStatus.Published, Due.AddDays(3), null));
        Assert.False(AssignmentRules.AcceptsWork(ContentStatus.Published, Due.AddDays(-2), Due.AddDays(-1)));
        Assert.True(AssignmentRules.AcceptsWork(ContentStatus.Published, Due.AddDays(-1), Due.AddDays(-1)));
        Assert.False(AssignmentRules.AcceptsWork(ContentStatus.Draft, Due, null));
        Assert.False(AssignmentRules.AcceptsWork(ContentStatus.Archived, Due, null));
    }

    [Fact]
    public void Late_OnlyAfterTheDueDatePlusGrace()
    {
        Assert.False(AssignmentRules.IsLate(Due.AddSeconds(29), Due));
        Assert.True(AssignmentRules.IsLate(Due.AddSeconds(31), Due));
        Assert.False(AssignmentRules.IsLate(Due.AddYears(1), null));
    }

    [Fact]
    public void Content_GradeAndEditing()
    {
        Assert.False(AssignmentRules.HasContent("  ", 0));
        Assert.True(AssignmentRules.HasContent(null, 1));
        Assert.True(AssignmentRules.HasContent("answer", 0));

        Assert.True(AssignmentRules.IsValidGrade(0m, 10m));
        Assert.True(AssignmentRules.IsValidGrade(10m, 10m));
        Assert.False(AssignmentRules.IsValidGrade(10.01m, 10m));
        Assert.False(AssignmentRules.IsValidGrade(-1m, 10m));

        Assert.True(AssignmentRules.CanEdit(SubmissionStatus.Draft));
        Assert.True(AssignmentRules.CanEdit(SubmissionStatus.Submitted));
        Assert.False(AssignmentRules.CanEdit(SubmissionStatus.Graded));
    }

    [Theory]
    [InlineData(ContentStatus.Draft, ContentStatus.Published, false, null)]
    [InlineData(ContentStatus.Published, ContentStatus.Archived, true, null)]
    [InlineData(ContentStatus.Archived, ContentStatus.Published, true, null)]
    [InlineData(ContentStatus.Published, ContentStatus.Draft, false, null)]
    [InlineData(ContentStatus.Published, ContentStatus.Draft, true, AssignmentRules.StatusProblem.HasSubmissions)]
    [InlineData(ContentStatus.Draft, ContentStatus.Archived, false, AssignmentRules.StatusProblem.NotAllowed)]
    [InlineData(ContentStatus.Published, ContentStatus.Published, true, null)]
    public void StatusChanges(ContentStatus from, ContentStatus to, bool hasSubmissions, AssignmentRules.StatusProblem? expected) =>
        Assert.Equal(expected, AssignmentRules.CheckStatusChange(from, to, hasSubmissions));
}
