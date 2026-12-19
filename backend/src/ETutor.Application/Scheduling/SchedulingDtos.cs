using ETutor.Domain.Scheduling;
using FluentValidation;

namespace ETutor.Application.Scheduling;

// ---- Availability (teacher wall-clock time in the teacher's zone)

public sealed record AvailabilityWindowDto(DayOfWeek Day, TimeOnly Start, TimeOnly End);

/// <summary>Replaces the teacher's whole weekly pattern.</summary>
public sealed record AvailabilityRequest(IReadOnlyList<AvailabilityWindowDto> Windows);

/// <summary>
/// Time off. With <see cref="CancelCoveredLessons"/> the teacher's lessons that start inside it are cancelled in the
/// same transaction (both people see them as cancelled, with the reason).
/// </summary>
public sealed record TimeOffRequest(DateTime StartUtc, DateTime EndUtc, string? Reason, bool CancelCoveredLessons = false);

public sealed record TimeOffDto(Guid Id, DateTime StartUtc, DateTime EndUtc, string? Reason, int CancelledLessons = 0);

public sealed record TeacherAvailabilityDto(string TimeZoneId, IReadOnlyList<AvailabilityWindowDto> Windows, IReadOnlyList<TimeOffDto> TimeOff);

/// <summary>
/// What a student sees before requesting lessons, all in the teacher's wall-clock time: weekly windows and the weekly
/// times already taken by confirmed lessons (times only, never who with).
/// </summary>
public sealed record PublicAvailabilityDto(
    Guid TeacherId,
    string TeacherName,
    string TimeZoneId,
    bool IsAcceptingStudents,
    IReadOnlyList<AvailabilityWindowDto> Windows,
    IReadOnlyList<AvailabilityWindowDto> Booked);

// ---- Booking requests

public sealed record BookingSlotRequest(DayOfWeek Day, TimeOnly Start, short DurationMinutes);

public sealed record CreateBookingRequest(
    Guid CourseId,
    DateOnly StartDate,
    DateOnly EndDate,
    LessonMode Mode,
    string? Note,
    IReadOnlyList<BookingSlotRequest> Slots);

/// <summary>
/// One weekly lesson in a request. <see cref="Approved"/> once confirmed; <see cref="HasConflict"/> (pending requests,
/// teacher view) when it would clash with lessons already booked for the teacher or the student.
/// </summary>
public sealed record BookingSlotDto(Guid Id, DayOfWeek Day, TimeOnly Start, short DurationMinutes, bool Approved, bool HasConflict);

public sealed record BookingRequestDto(
    Guid Id,
    Guid TeacherId,
    string TeacherName,
    Guid StudentId,
    string StudentName,
    Guid CourseId,
    string CourseTitle,
    BookingRequestStatus Status,
    DateOnly StartDate,
    DateOnly EndDate,
    string TimeZoneId,
    LessonMode Mode,
    string? StudentNote,
    string? DecisionNote,
    DateTime RequestedAtUtc,
    DateTime? DecidedAtUtc,
    int SessionCount,
    IReadOnlyList<BookingSlotDto> Slots);

/// <summary>Approves the chosen slots (all of them or some); the link or place applies to every approved slot.</summary>
public sealed record ApproveBookingRequest(IReadOnlyList<Guid> SlotIds, string? MeetingUrl, string? Location, string? Note);

public sealed record BookingDecisionRequest(string? Note);

/// <summary>
/// When each requested weekly lesson first happens, in UTC, so the app can show it in the student's own time zone
/// next to the teacher's (null when no lesson of that slot falls inside the dates).
/// </summary>
public sealed record BookingSlotPreviewDto(DayOfWeek Day, TimeOnly Start, short DurationMinutes, DateTime? FirstStartUtc);

// ---- Sessions

public sealed record SessionDto(
    Guid Id,
    Guid RecurringBookingId,
    Guid TeacherId,
    string TeacherName,
    Guid StudentId,
    string StudentName,
    string CourseTitle,
    DateTime StartUtc,
    DateTime EndUtc,
    DateTime OriginalStartUtc,
    SessionStatus Status,
    LessonMode Mode,
    string? MeetingUrl,
    string? Location,
    string TeacherTimeZoneId,
    string? ChangeReason,
    bool CanCancel,
    bool CanReschedule);

public sealed record CancelSessionRequest(string? Reason);

public sealed record RescheduleSessionRequest(DateTime StartUtc, string? Reason);

// ---- Validators

internal sealed class AvailabilityRequestValidator : AbstractValidator<AvailabilityRequest>
{
    public AvailabilityRequestValidator()
    {
        RuleFor(request => request.Windows).NotNull();
        RuleFor(request => request.Windows.Count).LessThanOrEqualTo(7 * SchedulingRules.MaxWindowsPerDay).When(request => request.Windows is not null);
        RuleForEach(request => request.Windows).ChildRules(window => window.RuleFor(item => item.Day).IsInEnum());
    }
}

internal sealed class TimeOffRequestValidator : AbstractValidator<TimeOffRequest>
{
    public TimeOffRequestValidator()
    {
        RuleFor(request => request.EndUtc).GreaterThan(request => request.StartUtc).WithMessage("Time off must end after it starts.");
        RuleFor(request => request.EndUtc).Must((request, end) => end - request.StartUtc <= TimeSpan.FromDays(366))
            .WithMessage("Time off can be at most a year long.");
        RuleFor(request => request.Reason).MaximumLength(200);
    }
}

internal sealed class CreateBookingRequestValidator : AbstractValidator<CreateBookingRequest>
{
    public CreateBookingRequestValidator()
    {
        RuleFor(request => request.Mode).IsInEnum();
        RuleFor(request => request.Note).MaximumLength(SchedulingRules.NoteMax);
        RuleFor(request => request.Slots).NotEmpty().Must(slots => slots.Count <= SchedulingRules.MaxSlotsPerRequest)
            .WithMessage($"Ask for at most {SchedulingRules.MaxSlotsPerRequest} lessons a week.");
        RuleForEach(request => request.Slots).ChildRules(slot =>
        {
            slot.RuleFor(item => item.Day).IsInEnum();
            slot.RuleFor(item => item.DurationMinutes).Must(minutes => SchedulingRules.IsAllowedDuration(minutes))
                .WithMessage("Lessons last 1 or 2 hours.");
            slot.RuleFor(item => item.Start).Must(SchedulingRules.IsOnGrid).WithMessage("Lessons start on the quarter hour.");
        });
    }
}

internal sealed class ApproveBookingRequestValidator : AbstractValidator<ApproveBookingRequest>
{
    public ApproveBookingRequestValidator()
    {
        RuleFor(request => request.SlotIds).NotEmpty();
        RuleFor(request => request.MeetingUrl).MaximumLength(500)
            .Must(url => url is null || (Uri.TryCreate(url, UriKind.Absolute, out var uri) && uri.Scheme == Uri.UriSchemeHttps))
            .WithMessage("The meeting link must be an https:// address.");
        RuleFor(request => request.Location).MaximumLength(SchedulingRules.LocationMax);
        RuleFor(request => request.Note).MaximumLength(SchedulingRules.NoteMax);
    }
}

internal sealed class BookingDecisionRequestValidator : AbstractValidator<BookingDecisionRequest>
{
    public BookingDecisionRequestValidator() => RuleFor(request => request.Note).MaximumLength(SchedulingRules.NoteMax);
}

internal sealed class CancelSessionRequestValidator : AbstractValidator<CancelSessionRequest>
{
    public CancelSessionRequestValidator() => RuleFor(request => request.Reason).MaximumLength(300);
}

internal sealed class RescheduleSessionRequestValidator : AbstractValidator<RescheduleSessionRequest>
{
    public RescheduleSessionRequestValidator()
    {
        RuleFor(request => request.StartUtc).Must(SchedulingRules.IsOnGrid).WithMessage("Lessons start on the quarter hour.");
        RuleFor(request => request.Reason).MaximumLength(300);
    }
}
