using Microsoft.Extensions.Logging;

namespace ETutor.Application.Scheduling;

/// <summary>Scheduling events (EventId range 5000-5099). IDs only; never notes or names.</summary>
internal static partial class SchedulingLog
{
    [LoggerMessage(EventId = 5000, EventName = "booking.requested", Level = LogLevel.Information,
        Message = "Booking request {RequestId} created for teacher {TeacherId}")]
    public static partial void Requested(ILogger logger, Guid requestId, Guid teacherId);

    [LoggerMessage(EventId = 5001, EventName = "booking.approved", Level = LogLevel.Information,
        Message = "Booking request {RequestId} approved: {SlotCount} slots, {SessionCount} sessions")]
    public static partial void Approved(ILogger logger, Guid requestId, int slotCount, int sessionCount);

    [LoggerMessage(EventId = 5002, EventName = "booking.slot_conflict", Level = LogLevel.Information,
        Message = "Booking change for {EntityId} refused: a time is already reserved")]
    public static partial void SlotConflict(ILogger logger, Guid entityId);

    [LoggerMessage(EventId = 5003, EventName = "booking.decided", Level = LogLevel.Information,
        Message = "Booking request {RequestId} moved to {Status}")]
    public static partial void Decided(ILogger logger, Guid requestId, string status);

    [LoggerMessage(EventId = 5004, EventName = "session.changed", Level = LogLevel.Information,
        Message = "Session {SessionId} {Change}")]
    public static partial void SessionChanged(ILogger logger, Guid sessionId, string change);
}
