using ETutor.Domain.Assessments;

namespace ETutor.UnitTests;

public sealed class PerformanceRulesTests
{
    private static readonly Guid Student = Guid.NewGuid();
    private static readonly Guid Forces = Guid.NewGuid();
    private static readonly Guid Energy = Guid.NewGuid();
    private static readonly Guid Unit1 = Guid.NewGuid();
    private static readonly Guid Lesson1 = Guid.NewGuid();

    private static AnsweredQuestion Q(Guid? topic, bool correct, decimal points = 1m, Guid? unit = null, Guid? lesson = null) =>
        new(Student, topic, unit, lesson, points, correct ? points : 0m, correct);

    [Theory]
    [InlineData(2, 100, PerformanceLevel.NotEnoughData)]
    [InlineData(3, 49.99, PerformanceLevel.NeedsWork)]
    [InlineData(3, 50, PerformanceLevel.Developing)]
    [InlineData(10, 79.99, PerformanceLevel.Developing)]
    [InlineData(10, 80, PerformanceLevel.Strong)]
    [InlineData(0, 0, PerformanceLevel.NotEnoughData)]
    public void Level_NeedsEnoughQuestions_ThenFollowsTheThresholds(int questions, double percent, PerformanceLevel expected) =>
        Assert.Equal(expected, PerformanceRules.Level(questions, (decimal)percent));

    [Fact]
    public void Group_IsTheTopic_ThenTheUnit_ThenTheLesson()
    {
        Assert.Equal(new PerformanceGroup(PerformanceGroupKind.Topic, Forces), PerformanceRules.GroupOf(Forces, Unit1, Lesson1));
        Assert.Equal(new PerformanceGroup(PerformanceGroupKind.Unit, Unit1), PerformanceRules.GroupOf(null, Unit1, Lesson1));
        Assert.Equal(new PerformanceGroup(PerformanceGroupKind.Lesson, Lesson1), PerformanceRules.GroupOf(null, null, Lesson1));
        Assert.Equal(new PerformanceGroup(PerformanceGroupKind.Untagged, null), PerformanceRules.GroupOf(null, null, null));
    }

    [Fact]
    public void Tally_WeighsByPoints()
    {
        // One 3-point question right, one 1-point wrong: 1 of 2 questions, but 75 % of the points.
        var tally = PerformanceRules.Tally([Q(Forces, true, 3m), Q(Forces, false, 1m)]);
        Assert.Equal((2, 1, 3m, 4m, 75m), (tally.QuestionCount, tally.CorrectCount, tally.PointsAwarded, tally.PointsPossible, tally.Percent));
        Assert.Equal(PerformanceLevel.NotEnoughData, tally.Level);
        Assert.Equal(0m, PerformanceRules.Tally([]).Percent);
    }

    [Fact]
    public void Groups_AreListedWeakestFirst_WithTooLittleDataLast()
    {
        var groups = PerformanceRules.ByGroup(
        [
            Q(Forces, true), Q(Forces, true), Q(Forces, true), // 100 %
            Q(Energy, false), Q(Energy, true), Q(Energy, false), // 33 %
            Q(null, false, unit: Unit1), // one question: too early to judge, even at 0 %
        ]);

        Assert.Equal([Energy, Forces, Unit1], groups.Select(item => item.Group.Id!.Value));
        Assert.Equal(
            [PerformanceLevel.NeedsWork, PerformanceLevel.Strong, PerformanceLevel.NotEnoughData],
            groups.Select(item => item.Tally.Level));
        Assert.Equal(33.33m, groups[0].Tally.Percent);
    }
}
