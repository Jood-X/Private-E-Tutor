namespace ETutor.Domain.Scheduling;

/// <summary>A weekly window in wall-clock time.</summary>
public readonly record struct WeeklyWindow(DayOfWeek Day, TimeOnly Start, TimeOnly End);

/// <summary>A span of time in UTC.</summary>
public readonly record struct UtcRange(DateTime StartUtc, DateTime EndUtc)
{
    public bool Overlaps(UtcRange other) => StartUtc < other.EndUtc && other.StartUtc < EndUtc;
}

/// <summary>Pure scheduling rules (design section 7, decision D33). Unit-tested; the server is the only place that books.</summary>
public static class SchedulingRules
{
    /// <summary>Allowed lesson lengths (also a check constraint).</summary>
    public static readonly IReadOnlyList<short> Durations = [60, 120];

    /// <summary>Reservations use a 15-minute UTC grid, fine enough for zones with :30 and :45 offsets.</summary>
    public static readonly TimeSpan Cell = TimeSpan.FromMinutes(15);

    public const int MaxSlotsPerRequest = 7;
    public const int MaxBookingWeeks = 26;
    public const int MaxWindowsPerDay = 6;
    public const int NoteMax = 500;
    public const int LocationMax = 300;

    /// <summary>Students can cancel a session until this long before it starts; teachers until it starts.</summary>
    public static readonly TimeSpan StudentCancelNotice = TimeSpan.FromHours(24);

    public static bool IsAllowedDuration(int minutes) => Durations.Contains((short)minutes);

    /// <summary>Lessons start on the quarter hour (local), which keeps them on the UTC grid in every zone.</summary>
    public static bool IsOnGrid(TimeOnly time) => time.Second == 0 && time.Millisecond == 0 && time.Minute % 15 == 0;

    public static bool IsOnGrid(DateTime utc) => utc.Ticks % Cell.Ticks == 0;

    /// <summary>
    /// The UTC instant of a wall-clock time in a zone. A time skipped by a spring-forward gap moves forward by the gap
    /// (02:30 in a 02:00→03:00 gap becomes 03:30); an ambiguous fall-back time takes the earlier instant.
    /// </summary>
    public static DateTime ToUtc(DateOnly date, TimeOnly time, TimeZoneInfo zone)
    {
        ArgumentNullException.ThrowIfNull(zone);
        var local = date.ToDateTime(time, DateTimeKind.Unspecified);
        TimeSpan offset;
        if (zone.IsInvalidTime(local))
        {
            // Read with the offset in force before the gap, the instant lands "gap" later on the new clock.
            offset = zone.GetUtcOffset(local.AddDays(-1));
        }
        else if (zone.IsAmbiguousTime(local))
        {
            offset = zone.GetAmbiguousTimeOffsets(local).Max();
        }
        else
        {
            offset = zone.GetUtcOffset(local);
        }

        return DateTime.SpecifyKind(local - offset, DateTimeKind.Utc);
    }

    /// <summary>Every occurrence of a weekly lesson between two dates (inclusive), as UTC ranges.</summary>
    public static IReadOnlyList<UtcRange> Occurrences(
        DateOnly startDate, DateOnly endDate, DayOfWeek day, TimeOnly start, int durationMinutes, TimeZoneInfo zone)
    {
        List<UtcRange> occurrences = [];
        var first = startDate.AddDays(((int)day - (int)startDate.DayOfWeek + 7) % 7);
        for (var date = first; date <= endDate; date = date.AddDays(7))
        {
            var startUtc = ToUtc(date, start, zone);
            occurrences.Add(new UtcRange(startUtc, startUtc.AddMinutes(durationMinutes)));
        }

        return occurrences;
    }

    /// <summary>The 15-minute cells a range covers (the range is widened to the grid).</summary>
    public static IEnumerable<DateTime> Cells(UtcRange range)
    {
        var cell = new DateTime(range.StartUtc.Ticks - (range.StartUtc.Ticks % Cell.Ticks), DateTimeKind.Utc);
        for (; cell < range.EndUtc; cell = cell.Add(Cell))
        {
            yield return cell;
        }
    }

    /// <summary>True when the lesson lies entirely inside one of the day's windows (lessons don't cross midnight).</summary>
    public static bool FitsAvailability(IEnumerable<WeeklyWindow> windows, DayOfWeek day, TimeOnly start, int durationMinutes)
    {
        var end = start.AddMinutes(durationMinutes, out var wrappedDays);
        return wrappedDays == 0 && end > start
            && windows.Any(window => window.Day == day && window.Start <= start && end <= window.End);
    }

    /// <summary>Windows must start before they end and must not overlap on the same day.</summary>
    public static bool AreValidWindows(IReadOnlyList<WeeklyWindow> windows) =>
        windows.All(window => window.Start < window.End && IsOnGrid(window.Start) && IsOnGrid(window.End))
        && windows.GroupBy(window => window.Day).All(day =>
        {
            var ordered = day.OrderBy(window => window.Start).ToList();
            return ordered.Count <= MaxWindowsPerDay
                && ordered.Zip(ordered.Skip(1)).All(pair => pair.First.End <= pair.Second.Start);
        });

    /// <summary>True when two weekly lessons of one request would overlap.</summary>
    public static bool SlotsOverlap(IReadOnlyList<(DayOfWeek Day, TimeOnly Start, int DurationMinutes)> slots) =>
        slots.GroupBy(slot => slot.Day).Any(day =>
        {
            var ordered = day.OrderBy(slot => slot.Start).ToList();
            return ordered.Zip(ordered.Skip(1)).Any(pair => pair.First.Start.AddMinutes(pair.First.DurationMinutes) > pair.Second.Start);
        });

    /// <summary>True when two weekly lessons clash in wall-clock time and their booking periods share a day.</summary>
    public static bool WeeklyOverlap(
        (DayOfWeek Day, TimeOnly Start, int DurationMinutes, DateOnly From, DateOnly To) first,
        (DayOfWeek Day, TimeOnly Start, int DurationMinutes, DateOnly From, DateOnly To) second) =>
        first.Day == second.Day
        && first.From <= second.To && second.From <= first.To
        && first.Start < second.Start.AddMinutes(second.DurationMinutes)
        && second.Start < first.Start.AddMinutes(first.DurationMinutes);

    /// <summary>A booking period: starts today or later and lasts at most <see cref="MaxBookingWeeks"/> weeks.</summary>
    public static bool IsValidPeriod(DateOnly today, DateOnly startDate, DateOnly endDate) =>
        startDate >= today && endDate >= startDate && endDate.DayNumber - startDate.DayNumber < MaxBookingWeeks * 7;

    /// <summary>Who may cancel a session, and until when.</summary>
    public static bool CanCancel(bool isTeacher, SessionStatus status, DateTime startUtc, DateTime nowUtc) =>
        status != SessionStatus.Cancelled
        && (isTeacher ? nowUtc < startUtc : nowUtc <= startUtc - StudentCancelNotice);
}
