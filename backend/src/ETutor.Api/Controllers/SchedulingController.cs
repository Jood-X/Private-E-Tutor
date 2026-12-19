using ETutor.Api.Common;
using ETutor.Api.Security;
using ETutor.Application.Scheduling;
using ETutor.Domain.Scheduling;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace ETutor.Api.Controllers;

/// <summary>
/// Private lessons (design section 7, D33): teacher availability, booking requests and lesson sessions. Everything here is
/// personal, so every response is <c>no-store</c>. Another person's request or session answers 404.
/// </summary>
[Route(ApiRoutes.V1)]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status401Unauthorized)]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status403Forbidden)]
public sealed class SchedulingController(AvailabilityService availability, BookingService bookings, SessionService sessions) : ApiControllerBase
{
    // ---- Teacher: availability and time off

    [Authorize(Policy = Policies.Teacher)]
    [HttpGet("teacher/availability")]
    [ProducesResponseType<ApiResponse<TeacherAvailabilityDto>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<TeacherAvailabilityDto>>> MyAvailability(CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await availability.MineAsync(cancellationToken));
    }

    /// <summary>Replaces the weekly pattern from today. Confirmed lessons don't move.</summary>
    [Authorize(Policy = Policies.Teacher)]
    [HttpPut("teacher/availability")]
    [ProducesResponseType<ApiResponse<TeacherAvailabilityDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    public async Task<ActionResult<ApiResponse<TeacherAvailabilityDto>>> ReplaceAvailability(AvailabilityRequest request, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await availability.ReplaceAsync(request, cancellationToken));
    }

    [Authorize(Policy = Policies.Teacher)]
    [HttpPost("teacher/time-off")]
    [ProducesResponseType<ApiResponse<TimeOffDto>>(StatusCodes.Status201Created)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    public async Task<ActionResult<ApiResponse<TimeOffDto>>> AddTimeOff(TimeOffRequest request, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await availability.AddTimeOffAsync(request, cancellationToken), StatusCodes.Status201Created);
    }

    [Authorize(Policy = Policies.Teacher)]
    [HttpDelete("teacher/time-off/{timeOffId:guid}")]
    [ProducesResponseType<ApiResponse<bool>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status404NotFound)]
    public async Task<ActionResult<ApiResponse<bool>>> DeleteTimeOff(Guid timeOffId, CancellationToken cancellationToken) =>
        FromResult(await availability.DeleteTimeOffAsync(timeOffId, cancellationToken));

    // ---- Teacher: requests

    [Authorize(Policy = Policies.Teacher)]
    [HttpGet("teacher/bookings")]
    [ProducesResponseType<ApiResponse<IReadOnlyList<BookingRequestDto>>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<BookingRequestDto>>>> Incoming(
        [FromQuery] BookingRequestStatus? status, CancellationToken cancellationToken)
    {
        NoStore();
        return OkResponse(await bookings.IncomingAsync(status, cancellationToken));
    }

    /// <summary>Approves some or all slots; 409 <c>booking.slot_unavailable</c> when a time was taken meanwhile.</summary>
    [Authorize(Policy = Policies.Teacher)]
    [HttpPost("teacher/bookings/{requestId:guid}/approve")]
    [ProducesResponseType<ApiResponse<BookingRequestDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status404NotFound)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status409Conflict)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status422UnprocessableEntity)]
    public async Task<ActionResult<ApiResponse<BookingRequestDto>>> Approve(
        Guid requestId, ApproveBookingRequest request, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await bookings.ApproveAsync(requestId, request, cancellationToken));
    }

    [Authorize(Policy = Policies.Teacher)]
    [HttpPost("teacher/bookings/{requestId:guid}/reject")]
    [ProducesResponseType<ApiResponse<BookingRequestDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status404NotFound)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status409Conflict)]
    public async Task<ActionResult<ApiResponse<BookingRequestDto>>> Reject(
        Guid requestId, BookingDecisionRequest request, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await bookings.RejectAsync(requestId, request, cancellationToken));
    }

    // ---- Teacher: sessions

    [Authorize(Policy = Policies.Teacher)]
    [HttpGet("teacher/sessions")]
    [ProducesResponseType<ApiResponse<IReadOnlyList<SessionDto>>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<SessionDto>>>> TeacherSessions(
        [FromQuery] DateTime? from, [FromQuery] DateTime? to, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await sessions.ListAsync(asTeacher: true, from, to, cancellationToken));
    }

    [Authorize(Policy = Policies.Teacher)]
    [HttpPost("teacher/sessions/{sessionId:guid}/cancel")]
    [ProducesResponseType<ApiResponse<SessionDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status404NotFound)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status409Conflict)]
    public async Task<ActionResult<ApiResponse<SessionDto>>> TeacherCancel(
        Guid sessionId, CancelSessionRequest request, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await sessions.CancelAsync(sessionId, asTeacher: true, request, cancellationToken));
    }

    [Authorize(Policy = Policies.Teacher)]
    [HttpPost("teacher/sessions/{sessionId:guid}/reschedule")]
    [ProducesResponseType<ApiResponse<SessionDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status404NotFound)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status409Conflict)]
    public async Task<ActionResult<ApiResponse<SessionDto>>> Reschedule(
        Guid sessionId, RescheduleSessionRequest request, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await sessions.RescheduleAsync(sessionId, request, cancellationToken));
    }

    [Authorize(Policy = Policies.Teacher)]
    [HttpPost("teacher/recurring-bookings/{bookingId:guid}/end")]
    [ProducesResponseType<ApiResponse<int>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status404NotFound)]
    public async Task<ActionResult<ApiResponse<int>>> TeacherEndSeries(Guid bookingId, CancellationToken cancellationToken) =>
        FromResult(await sessions.EndSeriesAsync(bookingId, asTeacher: true, cancellationToken));

    // ---- Student

    /// <summary>A verified teacher's weekly windows (teacher's zone) and booked times for the next four weeks.</summary>
    [Authorize(Policy = Policies.Student)]
    [HttpGet("teachers/{teacherId:guid}/availability")]
    [ProducesResponseType<ApiResponse<PublicAvailabilityDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status404NotFound)]
    public async Task<ActionResult<ApiResponse<PublicAvailabilityDto>>> TeacherAvailability(Guid teacherId, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await availability.ForStudentsAsync(teacherId, cancellationToken));
    }

    /// <summary>When each requested weekly lesson first happens (UTC), for showing it in the student's own time.</summary>
    [Authorize(Policy = Policies.Student)]
    [HttpPost("learning/bookings/preview")]
    [ProducesResponseType<ApiResponse<IReadOnlyList<BookingSlotPreviewDto>>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<BookingSlotPreviewDto>>>> PreviewBooking(
        CreateBookingRequest request, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await bookings.PreviewAsync(request, cancellationToken));
    }

    [Authorize(Policy = Policies.Student)]
    [HttpPost("learning/bookings")]
    [ProducesResponseType<ApiResponse<BookingRequestDto>>(StatusCodes.Status201Created)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status409Conflict)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status422UnprocessableEntity)]
    public async Task<ActionResult<ApiResponse<BookingRequestDto>>> RequestLessons(CreateBookingRequest request, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await bookings.CreateAsync(request, cancellationToken), StatusCodes.Status201Created);
    }

    [Authorize(Policy = Policies.Student)]
    [HttpGet("learning/bookings")]
    [ProducesResponseType<ApiResponse<IReadOnlyList<BookingRequestDto>>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<BookingRequestDto>>>> MyRequests(CancellationToken cancellationToken)
    {
        NoStore();
        return OkResponse(await bookings.MineAsync(cancellationToken));
    }

    [Authorize(Policy = Policies.Student)]
    [HttpPost("learning/bookings/{requestId:guid}/withdraw")]
    [ProducesResponseType<ApiResponse<BookingRequestDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status404NotFound)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status409Conflict)]
    public async Task<ActionResult<ApiResponse<BookingRequestDto>>> Withdraw(Guid requestId, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await bookings.WithdrawAsync(requestId, cancellationToken));
    }

    [Authorize(Policy = Policies.Student)]
    [HttpGet("learning/sessions")]
    [ProducesResponseType<ApiResponse<IReadOnlyList<SessionDto>>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<SessionDto>>>> StudentSessions(
        [FromQuery] DateTime? from, [FromQuery] DateTime? to, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await sessions.ListAsync(asTeacher: false, from, to, cancellationToken));
    }

    /// <summary>Students can cancel until 24 hours before the lesson (D33).</summary>
    [Authorize(Policy = Policies.Student)]
    [HttpPost("learning/sessions/{sessionId:guid}/cancel")]
    [ProducesResponseType<ApiResponse<SessionDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status404NotFound)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status422UnprocessableEntity)]
    public async Task<ActionResult<ApiResponse<SessionDto>>> StudentCancel(
        Guid sessionId, CancelSessionRequest request, CancellationToken cancellationToken)
    {
        NoStore();
        return FromResult(await sessions.CancelAsync(sessionId, asTeacher: false, request, cancellationToken));
    }

    [Authorize(Policy = Policies.Student)]
    [HttpPost("learning/recurring-bookings/{bookingId:guid}/end")]
    [ProducesResponseType<ApiResponse<int>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status404NotFound)]
    public async Task<ActionResult<ApiResponse<int>>> StudentEndSeries(Guid bookingId, CancellationToken cancellationToken) =>
        FromResult(await sessions.EndSeriesAsync(bookingId, asTeacher: false, cancellationToken));
}
