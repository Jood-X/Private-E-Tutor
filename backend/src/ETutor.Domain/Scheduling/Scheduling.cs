namespace ETutor.Domain.Scheduling;

public enum BookingRequestStatus : byte
{
    Pending = 0,

    /// <summary>At least one slot was approved (approval may be partial).</summary>
    Approved = 1,
    Rejected = 2,
    Withdrawn = 3,
}

public enum LessonMode : byte
{
    Online = 1,
    InPerson = 2,
}

public enum RecurringBookingStatus : byte
{
    Active = 1,

    /// <summary>Ended early by the teacher or the student; its future sessions were cancelled.</summary>
    Ended = 2,
}

public enum SessionStatus : byte
{
    Scheduled = 1,
    Rescheduled = 2,
    Cancelled = 3,
}

/// <summary>
/// A weekly window when the teacher teaches, in the teacher's wall-clock time and zone (design section 7). It never
/// reserves time; it only limits what students may request.
/// </summary>
public sealed class TeacherAvailabilityRule
{
    public Guid Id { get; set; }

    public Guid TeacherId { get; set; }

    public DayOfWeek DayOfWeek { get; set; }

    public TimeOnly StartLocalTime { get; set; }

    public TimeOnly EndLocalTime { get; set; }

    /// <summary>Copied from the profile so a later zone change doesn't silently move the window.</summary>
    public required string TimeZoneId { get; set; }

    public DateOnly EffectiveFrom { get; set; }

    /// <summary>Null while the rule is current; set when the weekly pattern is replaced.</summary>
    public DateOnly? EffectiveTo { get; set; }
}

/// <summary>Time off (a holiday, a trip). Sessions are not generated inside it.</summary>
public sealed class TeacherUnavailability
{
    public Guid Id { get; set; }

    public Guid TeacherId { get; set; }

    public DateTime StartUtc { get; set; }

    public DateTime EndUtc { get; set; }

    public string? Reason { get; set; }
}

/// <summary>A student's request for weekly private lessons. Pending requests never reserve time.</summary>
public sealed class BookingRequest
{
    public Guid Id { get; set; }

    public Guid TeacherId { get; set; }

    public Guid StudentId { get; set; }

    public Guid CourseId { get; set; }

    public BookingRequestStatus Status { get; set; } = BookingRequestStatus.Pending;

    /// <summary>First and last day of the booking period, in the teacher's zone.</summary>
    public DateOnly StartDate { get; set; }

    public DateOnly EndDate { get; set; }

    /// <summary>The teacher's zone when the request was made; slots are in this zone's wall-clock time.</summary>
    public required string TimeZoneId { get; set; }

    public LessonMode Mode { get; set; } = LessonMode.Online;

    public string? StudentNote { get; set; }

    public string? DecisionNote { get; set; }

    public DateTime RequestedAtUtc { get; set; }

    public DateTime? DecidedAtUtc { get; set; }

    public byte[] RowVersion { get; set; } = [];

    public List<BookingRequestSlot> Slots { get; set; } = [];
}

/// <summary>One weekly lesson asked for (e.g. Sunday 17:00 for 1 hour).</summary>
public sealed class BookingRequestSlot
{
    public Guid Id { get; set; }

    public Guid BookingRequestId { get; set; }

    public DayOfWeek DayOfWeek { get; set; }

    public TimeOnly StartLocalTime { get; set; }

    public short DurationMinutes { get; set; }
}

/// <summary>An approved weekly slot. Its sessions are materialized at approval.</summary>
public sealed class RecurringBooking
{
    public Guid Id { get; set; }

    public Guid BookingRequestSlotId { get; set; }

    public Guid TeacherId { get; set; }

    public Guid StudentId { get; set; }

    public DayOfWeek DayOfWeek { get; set; }

    public TimeOnly StartLocalTime { get; set; }

    public short DurationMinutes { get; set; }

    public required string TimeZoneId { get; set; }

    public DateOnly StartDate { get; set; }

    public DateOnly EndDate { get; set; }

    public RecurringBookingStatus Status { get; set; } = RecurringBookingStatus.Active;

    public LessonMode Mode { get; set; }

    public string? MeetingUrl { get; set; }

    public string? Location { get; set; }

    public List<LessonSession> Sessions { get; set; } = [];
}

/// <summary>One lesson. Confirmed sessions hold <see cref="SlotReservation"/> rows for both people.</summary>
public sealed class LessonSession
{
    public Guid Id { get; set; }

    public Guid RecurringBookingId { get; set; }

    public Guid TeacherId { get; set; }

    public Guid StudentId { get; set; }

    /// <summary>When it was first scheduled; identifies the occurrence even after rescheduling.</summary>
    public DateTime OriginalStartUtc { get; set; }

    public DateTime StartUtc { get; set; }

    public DateTime EndUtc { get; set; }

    public SessionStatus Status { get; set; } = SessionStatus.Scheduled;

    public Guid? ChangedByUserId { get; set; }

    public string? ChangeReason { get; set; }

    public byte[] RowVersion { get; set; } = [];

    public RecurringBooking? RecurringBooking { get; set; }
}

/// <summary>
/// One 15-minute UTC cell of one person's time. The primary key (UserId, SlotStartUtc) makes overlapping sessions for
/// the same person impossible at the database level (design section 7.2).
/// </summary>
public sealed class SlotReservation
{
    public Guid UserId { get; set; }

    public DateTime SlotStartUtc { get; set; }

    public Guid LessonSessionId { get; set; }
}
