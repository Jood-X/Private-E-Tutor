using ETutor.Domain.Assessments;
using ETutor.Domain.Content;

namespace ETutor.UnitTests;

public sealed class AssessmentRulesTests
{
    private static readonly DateTime Start = new(2026, 12, 1, 10, 0, 0, DateTimeKind.Utc);

    [Fact]
    public void Deadline_IsTheEarlierOfTimeLimitAndDueDate()
    {
        Assert.Equal(Start.AddMinutes(30), AssessmentRules.Deadline(Start, 30, null));
        Assert.Equal(Start.AddMinutes(10), AssessmentRules.Deadline(Start, 30, Start.AddMinutes(10)));
        Assert.Equal(Start.AddMinutes(30), AssessmentRules.Deadline(Start, 30, Start.AddDays(1)));
        Assert.Equal(Start.AddDays(1), AssessmentRules.Deadline(Start, null, Start.AddDays(1)));
        Assert.Null(AssessmentRules.Deadline(Start, null, null));
    }

    [Fact]
    public void AnswersAreAcceptedDuringTheGracePeriodOnly()
    {
        var deadline = Start.AddMinutes(30);
        Assert.False(AssessmentRules.IsExpired(deadline.AddSeconds(29), deadline));
        Assert.True(AssessmentRules.IsExpired(deadline.AddSeconds(31), deadline));
        Assert.False(AssessmentRules.IsExpired(Start.AddYears(1), null));
    }

    [Fact]
    public void Availability_RespectsTheWindow()
    {
        Assert.False(AssessmentRules.IsOpen(Start, Start.AddMinutes(1), null));
        Assert.True(AssessmentRules.IsOpen(Start, Start, Start.AddDays(1)));
        Assert.False(AssessmentRules.IsOpen(Start.AddDays(1), null, Start.AddDays(1)));
    }

    [Fact]
    public void Scoring_IsAllOrNothing()
    {
        var a = Guid.NewGuid();
        var b = Guid.NewGuid();
        var c = Guid.NewGuid();

        Assert.Equal((true, 2m), AssessmentRules.Score([a, b], [b, a], 2m));
        Assert.Equal((false, 0m), AssessmentRules.Score([a, b], [a], 2m));       // missing one
        Assert.Equal((false, 0m), AssessmentRules.Score([a, b], [a, b, c], 2m)); // selecting everything
        Assert.Equal((false, 0m), AssessmentRules.Score([a], [], 1m));           // unanswered
    }

    [Theory]
    [InlineData(QuestionType.SingleChoice, 4, 1, null)]
    [InlineData(QuestionType.SingleChoice, 4, 2, AssessmentRules.OptionsProblem.CorrectCount)]
    [InlineData(QuestionType.SingleChoice, 1, 1, AssessmentRules.OptionsProblem.Count)]
    [InlineData(QuestionType.SingleChoice, 7, 1, AssessmentRules.OptionsProblem.Count)]
    [InlineData(QuestionType.MultipleChoice, 5, 3, null)]
    [InlineData(QuestionType.MultipleChoice, 5, 0, AssessmentRules.OptionsProblem.CorrectCount)]
    [InlineData(QuestionType.TrueFalse, 2, 1, null)]
    [InlineData(QuestionType.TrueFalse, 3, 1, AssessmentRules.OptionsProblem.Count)]
    public void OptionsMustMatchTheQuestionType(QuestionType type, int options, int correct, AssessmentRules.OptionsProblem? problem) =>
        Assert.Equal(problem, AssessmentRules.CheckOptions(type, options, correct));

    [Fact]
    public void Shuffle_IsADeterministicPermutation()
    {
        var attempt = Guid.NewGuid();
        var question = Guid.NewGuid();

        var first = AssessmentRules.Shuffle(attempt, question, 6);
        var again = AssessmentRules.Shuffle(attempt, question, 6);

        Assert.Equal(first, again);
        Assert.Equal(Enumerable.Range(0, 6), first.Order());
        Assert.Equal([0], AssessmentRules.Shuffle(attempt, question, 1));
    }

    [Fact]
    public void Shuffle_DiffersBetweenAttempts()
    {
        var question = Guid.NewGuid();
        var orders = Enumerable.Range(0, 20)
            .Select(_ => string.Join(',', AssessmentRules.Shuffle(Guid.NewGuid(), question, 6)))
            .ToHashSet();

        Assert.True(orders.Count > 10);
    }

    [Theory]
    [InlineData(ReviewPolicy.AfterSubmit, true, false, true)]
    [InlineData(ReviewPolicy.AfterSubmit, false, false, false)]
    [InlineData(ReviewPolicy.AfterDueDate, true, false, false)]
    [InlineData(ReviewPolicy.AfterDueDate, true, true, true)]
    [InlineData(ReviewPolicy.Never, true, true, false)]
    public void ReviewFollowsThePolicy(ReviewPolicy policy, bool submitted, bool afterDue, bool expected)
    {
        var due = Start.AddDays(1);
        var now = afterDue ? due.AddMinutes(1) : due.AddMinutes(-1);

        Assert.Equal(expected, AssessmentRules.CanReview(policy, submitted, now, due));
    }

    [Fact]
    public void CountedScore_UsesHighestOrLatest()
    {
        (int, decimal)[] attempts = [(1, 8m), (2, 5m)];

        Assert.Equal(8m, AssessmentRules.CountedScore(AttemptScoring.Highest, attempts));
        Assert.Equal(5m, AssessmentRules.CountedScore(AttemptScoring.Latest, attempts));
        Assert.Null(AssessmentRules.CountedScore(AttemptScoring.Highest, []));
    }

    [Theory]
    [InlineData(ContentStatus.Draft, ContentStatus.Published, 0, false, AssessmentRules.StatusProblem.NoQuestions)]
    [InlineData(ContentStatus.Draft, ContentStatus.Published, 3, false, null)]
    [InlineData(ContentStatus.Published, ContentStatus.Draft, 3, true, AssessmentRules.StatusProblem.HasAttempts)]
    [InlineData(ContentStatus.Published, ContentStatus.Draft, 3, false, null)]
    [InlineData(ContentStatus.Published, ContentStatus.Archived, 3, true, null)]
    [InlineData(ContentStatus.Draft, ContentStatus.Archived, 3, false, AssessmentRules.StatusProblem.NotAllowed)]
    public void StatusChanges(ContentStatus from, ContentStatus to, int questions, bool attempts, AssessmentRules.StatusProblem? problem) =>
        Assert.Equal(problem, AssessmentRules.CheckStatusChange(from, to, questions, attempts));
}
