using ETutor.Domain.Scheduling;

namespace ETutor.UnitTests;

public sealed class SchedulingRulesTests
{
    private static readonly TimeZoneInfo Amman = TimeZoneInfo.FindSystemTimeZoneById("Asia/Amman");
    private static readonly TimeZoneInfo NewYork = TimeZoneInfo.FindSystemTimeZoneById("America/New_York");
    private static readonly TimeZoneInfo Kolkata = TimeZoneInfo.FindSystemTimeZoneById("Asia/Kolkata");

    private static DateTime Utc(int year, int month, int day, int hour, int minute = 0) =>
        new(year, month, day, hour, minute, 0, DateTimeKind.Utc);

    [Fact]
    public void ToUtc_UsesTheZoneOffset() =>
        Assert.Equal(Utc(2027, 1, 10, 14), SchedulingRules.ToUtc(new DateOnly(2027, 1, 10), new TimeOnly(17, 0), Amman));

    [Fact]
    public void ToUtc_FollowsDaylightSavingPerDate()
    {
        Assert.Equal(Utc(2027, 3, 13, 22), SchedulingRules.ToUtc(new DateOnly(2027, 3, 13), new TimeOnly(17, 0), NewYork)); // EST
        Assert.Equal(Utc(2027, 3, 15, 21), SchedulingRules.ToUtc(new DateOnly(2027, 3, 15), new TimeOnly(17, 0), NewYork)); // EDT
    }

    [Fact]
    public void ToUtc_SkippedTime_MovesForwardByTheGap() =>
        // 02:30 doesn't exist on 14 March 2027 in New York; it becomes 03:30 EDT.
        Assert.Equal(Utc(2027, 3, 14, 7, 30), SchedulingRules.ToUtc(new DateOnly(2027, 3, 14), new TimeOnly(2, 30), NewYork));

    [Fact]
    public void ToUtc_AmbiguousTime_TakesTheEarlierInstant() =>
        // 01:30 happens twice on 7 November 2027; the first one is 01:30 EDT = 05:30 UTC.
        Assert.Equal(Utc(2027, 11, 7, 5, 30), SchedulingRules.ToUtc(new DateOnly(2027, 11, 7), new TimeOnly(1, 30), NewYork));

    [Fact]
    public void Occurrences_AreWeekly_InsideThePeriod()
    {
        // Sunday 17:00 for an hour, from Wednesday 6 January to Sunday 24 January 2027.
        var occurrences = SchedulingRules.Occurrences(
            new DateOnly(2027, 1, 6), new DateOnly(2027, 1, 24), DayOfWeek.Sunday, new TimeOnly(17, 0), 60, Amman);
        Assert.Equal([Utc(2027, 1, 10, 14), Utc(2027, 1, 17, 14), Utc(2027, 1, 24, 14)], occurrences.Select(item => item.StartUtc));
        Assert.All(occurrences, item => Assert.Equal(TimeSpan.FromHours(1), item.EndUtc - item.StartUtc));
    }

    [Fact]
    public void Cells_CoverTheLessonOnTheQuarterHourGrid()
    {
        var cells = SchedulingRules.Cells(new UtcRange(Utc(2027, 1, 10, 14), Utc(2027, 1, 10, 15))).ToList();
        Assert.Equal([Utc(2027, 1, 10, 14), Utc(2027, 1, 10, 14, 15), Utc(2027, 1, 10, 14, 30), Utc(2027, 1, 10, 14, 45)], cells);
    }

    [Fact]
    public void Cells_WorkForHalfHourZones()
    {
        // 17:00 in Kolkata (+05:30) is 11:30 UTC: still on the grid, so two hours are exactly eight cells.
        var start = SchedulingRules.ToUtc(new DateOnly(2027, 1, 10), new TimeOnly(17, 0), Kolkata);
        Assert.True(SchedulingRules.IsOnGrid(start));
        Assert.Equal(8, SchedulingRules.Cells(new UtcRange(start, start.AddHours(2))).Count());
    }

    [Theory]
    [InlineData(16, 0, 60, true)]
    [InlineData(19, 0, 60, true)]
    [InlineData(19, 0, 120, false)] // runs past 20:00
    [InlineData(15, 45, 60, false)] // starts before the window
    [InlineData(23, 30, 60, false)] // would cross midnight
    public void FitsAvailability_RequiresTheWholeLessonInsideOneWindow(int hour, int minute, int duration, bool expected)
    {
        WeeklyWindow[] windows = [new(DayOfWeek.Sunday, new TimeOnly(16, 0), new TimeOnly(20, 0)), new(DayOfWeek.Sunday, new TimeOnly(23, 0), new TimeOnly(23, 45))];
        Assert.Equal(expected, SchedulingRules.FitsAvailability(windows, DayOfWeek.Sunday, new TimeOnly(hour, minute), duration));
        Assert.False(SchedulingRules.FitsAvailability(windows, DayOfWeek.Monday, new TimeOnly(16, 0), 60));
    }

    [Fact]
    public void AreValidWindows_RejectsOverlapsAndOffGridTimes()
    {
        Assert.True(SchedulingRules.AreValidWindows([new(DayOfWeek.Sunday, new(9, 0), new(12, 0)), new(DayOfWeek.Sunday, new(12, 0), new(14, 0))]));
        Assert.False(SchedulingRules.AreValidWindows([new(DayOfWeek.Sunday, new(9, 0), new(12, 0)), new(DayOfWeek.Sunday, new(11, 0), new(14, 0))]));
        Assert.False(SchedulingRules.AreValidWindows([new(DayOfWeek.Sunday, new(9, 10), new(12, 0))]));
        Assert.False(SchedulingRules.AreValidWindows([new(DayOfWeek.Sunday, new(12, 0), new(9, 0))]));
    }

    [Fact]
    public void SlotsOverlap_DetectsClashesOnTheSameDayOnly()
    {
        Assert.True(SchedulingRules.SlotsOverlap([(DayOfWeek.Sunday, new TimeOnly(17, 0), 120), (DayOfWeek.Sunday, new TimeOnly(18, 0), 60)]));
        Assert.False(SchedulingRules.SlotsOverlap([(DayOfWeek.Sunday, new TimeOnly(17, 0), 60), (DayOfWeek.Sunday, new TimeOnly(18, 0), 60)]));
        Assert.False(SchedulingRules.SlotsOverlap([(DayOfWeek.Sunday, new TimeOnly(17, 0), 120), (DayOfWeek.Tuesday, new TimeOnly(17, 0), 60)]));
    }

    [Fact]
    public void WeeklyOverlap_NeedsTheSameTimeAndSharedDates()
    {
        var from = new DateOnly(2027, 1, 1);
        var to = new DateOnly(2027, 3, 1);
        Assert.True(SchedulingRules.WeeklyOverlap((DayOfWeek.Sunday, new(17, 0), 60, from, to), (DayOfWeek.Sunday, new(17, 30), 60, from, to)));
        Assert.False(SchedulingRules.WeeklyOverlap((DayOfWeek.Sunday, new(17, 0), 60, from, to), (DayOfWeek.Sunday, new(18, 0), 60, from, to)));
        Assert.False(SchedulingRules.WeeklyOverlap((DayOfWeek.Sunday, new(17, 0), 60, from, to), (DayOfWeek.Sunday, new(17, 0), 60, to.AddDays(1), to.AddDays(30))));
    }

    [Fact]
    public void Durations_AreOneOrTwoHours()
    {
        Assert.True(SchedulingRules.IsAllowedDuration(60));
        Assert.True(SchedulingRules.IsAllowedDuration(120));
        Assert.False(SchedulingRules.IsAllowedDuration(90));
    }

    [Fact]
    public void IsValidPeriod_StartsTodayOrLater_AndHasALimit()
    {
        var today = new DateOnly(2027, 1, 1);
        Assert.True(SchedulingRules.IsValidPeriod(today, today, today.AddDays(SchedulingRules.MaxBookingWeeks * 7 - 1)));
        Assert.False(SchedulingRules.IsValidPeriod(today, today, today.AddDays(SchedulingRules.MaxBookingWeeks * 7)));
        Assert.False(SchedulingRules.IsValidPeriod(today, today.AddDays(-1), today));
        Assert.False(SchedulingRules.IsValidPeriod(today, today.AddDays(5), today.AddDays(4)));
    }

    [Fact]
    public void CanCancel_StudentsNeed24Hours_TeachersUntilTheStart()
    {
        var start = Utc(2027, 1, 10, 14);
        Assert.True(SchedulingRules.CanCancel(false, SessionStatus.Scheduled, start, start.AddHours(-24)));
        Assert.False(SchedulingRules.CanCancel(false, SessionStatus.Scheduled, start, start.AddHours(-23)));
        Assert.True(SchedulingRules.CanCancel(true, SessionStatus.Rescheduled, start, start.AddMinutes(-1)));
        Assert.False(SchedulingRules.CanCancel(true, SessionStatus.Scheduled, start, start));
        Assert.False(SchedulingRules.CanCancel(true, SessionStatus.Cancelled, start, start.AddDays(-3)));
    }
}
