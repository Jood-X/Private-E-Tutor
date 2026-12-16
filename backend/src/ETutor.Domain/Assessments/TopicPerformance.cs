namespace ETutor.Domain.Assessments;

/// <summary>What a performance group stands for (design section 8: topic, falling back to unit and then lesson).</summary>
public enum PerformanceGroupKind : byte
{
    Topic = 1,
    Unit = 2,
    Lesson = 3,

    /// <summary>Questions with no topic, unit or lesson.</summary>
    Untagged = 4,
}

/// <summary>How well a group of questions went.</summary>
public enum PerformanceLevel : byte
{
    /// <summary>Fewer than <see cref="PerformanceRules.MinQuestions"/> questions so far: too early to judge.</summary>
    NotEnoughData = 0,
    NeedsWork = 1,
    Developing = 2,
    Strong = 3,
}

/// <summary>One question as it was asked in a submitted attempt, with what it earned (unanswered = 0).</summary>
public sealed record AnsweredQuestion(
    Guid StudentId,
    Guid? TopicId,
    Guid? UnitId,
    Guid? LessonId,
    decimal PointsPossible,
    decimal PointsAwarded,
    bool IsCorrect);

/// <summary>The group a question counts toward.</summary>
public readonly record struct PerformanceGroup(PerformanceGroupKind Kind, Guid? Id);

/// <summary>Totals for one group (or a whole course).</summary>
public sealed record PerformanceTally(int QuestionCount, int CorrectCount, decimal PointsAwarded, decimal PointsPossible)
{
    public decimal Percent => AssessmentRules.Percent(PointsAwarded, PointsPossible);

    public PerformanceLevel Level => PerformanceRules.Level(QuestionCount, Percent);
}

/// <summary>Pure rules for performance by topic (decision D32). Unit-tested.</summary>
public static class PerformanceRules
{
    /// <summary>Below this many questions a group is shown but not judged.</summary>
    public const int MinQuestions = 3;

    /// <summary>Below this percent a group needs work.</summary>
    public const decimal NeedsWorkBelow = 50m;

    /// <summary>From this percent a group is strong.</summary>
    public const decimal StrongFrom = 80m;

    public static PerformanceLevel Level(int questionCount, decimal percent) =>
        questionCount < MinQuestions ? PerformanceLevel.NotEnoughData
        : percent < NeedsWorkBelow ? PerformanceLevel.NeedsWork
        : percent < StrongFrom ? PerformanceLevel.Developing
        : PerformanceLevel.Strong;

    /// <summary>The question's topic; without one its unit, then its lesson; otherwise "untagged".</summary>
    public static PerformanceGroup GroupOf(Guid? topicId, Guid? unitId, Guid? lessonId) =>
        topicId is { } topic ? new(PerformanceGroupKind.Topic, topic)
        : unitId is { } unit ? new(PerformanceGroupKind.Unit, unit)
        : lessonId is { } lesson ? new(PerformanceGroupKind.Lesson, lesson)
        : new(PerformanceGroupKind.Untagged, null);

    public static PerformanceTally Tally(IEnumerable<AnsweredQuestion> questions)
    {
        int count = 0, correct = 0;
        decimal awarded = 0m, possible = 0m;
        foreach (var question in questions)
        {
            count++;
            correct += question.IsCorrect ? 1 : 0;
            awarded += question.PointsAwarded;
            possible += question.PointsPossible;
        }

        return new PerformanceTally(count, correct, awarded, possible);
    }

    /// <summary>
    /// Groups the questions, weakest first: judged groups by percent (lowest first), then groups with too little data.
    /// Ties keep a stable order by group so the list doesn't jump around.
    /// </summary>
    public static IReadOnlyList<(PerformanceGroup Group, PerformanceTally Tally)> ByGroup(IEnumerable<AnsweredQuestion> questions) =>
        [.. questions
            .GroupBy(question => GroupOf(question.TopicId, question.UnitId, question.LessonId))
            .Select(group => (group.Key, Tally: Tally(group)))
            .OrderBy(item => item.Tally.Level == PerformanceLevel.NotEnoughData)
            .ThenBy(item => item.Tally.Percent)
            .ThenBy(item => item.Key.Kind)
            .ThenBy(item => item.Key.Id)];
}
