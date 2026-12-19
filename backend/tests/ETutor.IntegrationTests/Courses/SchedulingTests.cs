using System.Net;
using System.Net.Http.Json;
using ETutor.Application.Enrollments;
using ETutor.Application.Scheduling;
using ETutor.Domain.Enrollments;
using ETutor.Domain.Scheduling;
using ETutor.Infrastructure.Persistence;
using ETutor.IntegrationTests.Infrastructure;
using ETutor.IntegrationTests.Users;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace ETutor.IntegrationTests.Courses;

[Collection(ApiTestGroup.Name)]
public sealed class SchedulingTests(ApiFactory factory)
{
    private static readonly TimeZoneInfo Amman = TimeZoneInfo.FindSystemTimeZoneById("Asia/Amman");

    /// <summary>Four weeks starting a week from today (teacher's zone), so every lesson is in the future.</summary>
    private static (DateOnly Start, DateOnly End) Period()
    {
        var today = DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, Amman));
        return (today.AddDays(7), today.AddDays(7 + 27));
    }

    private static readonly BookingSlotRequest Sunday = new(DayOfWeek.Sunday, new TimeOnly(17, 0), 60);
    private static readonly BookingSlotRequest Tuesday = new(DayOfWeek.Tuesday, new TimeOnly(18, 0), 120);

    private async Task<PublishedCourse> CourseWithAvailabilityAsync()
    {
        var course = await factory.PublishedCourseAsync();
        await course.TeacherClient.ReadOkAsync<TeacherAvailabilityDto>(await course.TeacherClient.PutAsJsonAsync(
            "/api/v1/teacher/availability",
            new AvailabilityRequest(
            [
                new(DayOfWeek.Sunday, new TimeOnly(16, 0), new TimeOnly(20, 0)),
                new(DayOfWeek.Tuesday, new TimeOnly(16, 0), new TimeOnly(21, 0)),
            ])));
        return course;
    }

    private async Task<(HttpClient Client, Guid Id)> StudentAsync()
    {
        var auth = await factory.CreateClient().RegisterStudentAsync();
        return (factory.Authorized(auth.AccessToken), auth.User.Id);
    }

    private static async Task<BookingRequestDto> RequestAsync(HttpClient student, Guid courseId, params BookingSlotRequest[] slots)
    {
        var (start, end) = Period();
        return await student.ReadOkAsync<BookingRequestDto>(await student.PostAsJsonAsync(
            "/api/v1/learning/bookings", new CreateBookingRequest(courseId, start, end, LessonMode.Online, "Exam prep", slots)));
    }

    private static Task<HttpResponseMessage> ApproveAsync(HttpClient teacher, BookingRequestDto request, IEnumerable<Guid>? slotIds = null) =>
        teacher.PostAsJsonAsync(
            $"/api/v1/teacher/bookings/{request.Id}/approve",
            new ApproveBookingRequest([.. slotIds ?? request.Slots.Select(slot => slot.Id)], "https://meet.example.com/abc", null, null));

    private async Task<int> ReservationCountAsync(Guid userId)
    {
        using var scope = factory.Services.CreateScope();
        return await scope.ServiceProvider.GetRequiredService<AppDbContext>().SlotReservations.CountAsync(item => item.UserId == userId);
    }

    [Fact]
    public async Task Approval_MaterializesSessions_ReservesTime_AndEnrollsTheStudent()
    {
        var course = await CourseWithAvailabilityAsync();
        var (student, studentId) = await StudentAsync();

        var shown = await student.ReadOkAsync<PublicAvailabilityDto>(await student.GetAsync($"/api/v1/teachers/{course.Teacher.User.Id}/availability"));
        Assert.Equal(2, shown.Windows.Count);
        Assert.Equal("Asia/Amman", shown.TimeZoneId);

        var request = await RequestAsync(student, course.CourseId, Sunday, Tuesday);
        Assert.Equal(BookingRequestStatus.Pending, request.Status);
        Assert.Equal(0, await ReservationCountAsync(studentId)); // pending reserves nothing

        var approved = await course.TeacherClient.ReadOkAsync<BookingRequestDto>(await ApproveAsync(course.TeacherClient, request));
        var after = await student.ReadOkAsync<PublicAvailabilityDto>(await student.GetAsync($"/api/v1/teachers/{course.Teacher.User.Id}/availability"));
        Assert.Equal(
            [new AvailabilityWindowDto(DayOfWeek.Sunday, new(17, 0), new(18, 0)), new AvailabilityWindowDto(DayOfWeek.Tuesday, new(18, 0), new(20, 0))],
            after.Booked);
        Assert.Equal(BookingRequestStatus.Approved, approved.Status);
        Assert.Equal(8, approved.SessionCount); // 4 weeks x 2 lessons
        Assert.All(approved.Slots, slot => Assert.True(slot.Approved));

        // 4 one-hour lessons (4 cells) + 4 two-hour lessons (8 cells), for each person.
        Assert.Equal(48, await ReservationCountAsync(studentId));
        Assert.Equal(48, await ReservationCountAsync(course.Teacher.User.Id));

        var (start, end) = Period();
        var from = start.ToDateTime(TimeOnly.MinValue, DateTimeKind.Utc).AddDays(-1);
        var sessions = await student.ReadOkAsync<List<SessionDto>>(
            await student.GetAsync($"/api/v1/learning/sessions?from={from:O}&to={from.AddDays(31):O}"));
        Assert.Equal(8, sessions.Count);
        var firstSunday = sessions.First(session => session.EndUtc - session.StartUtc == TimeSpan.FromHours(1));
        Assert.Equal(14, firstSunday.StartUtc.Hour); // 17:00 in Amman (UTC+3)
        Assert.Equal("https://meet.example.com/abc", firstSunday.MeetingUrl);
        Assert.True(firstSunday.CanCancel);
        Assert.False(firstSunday.CanReschedule);
        Assert.True(sessions.TrueForAll(session => DateOnly.FromDateTime(session.StartUtc) <= end));

        // Decision D14: the student is now enrolled.
        var enrollments = await student.ReadOkAsync<List<MyEnrollmentDto>>(await student.GetAsync("/api/v1/learning/enrollments"));
        Assert.Contains(enrollments, item => item.CourseId == course.CourseId && item.Status == EnrollmentStatus.Approved);
    }

    [Fact]
    public async Task Request_IsCheckedAgainstAvailability_AndCannotBeDuplicated()
    {
        var course = await CourseWithAvailabilityAsync();
        var (student, _) = await StudentAsync();
        var (start, end) = Period();

        var outside = await student.PostAsJsonAsync("/api/v1/learning/bookings", new CreateBookingRequest(
            course.CourseId, start, end, LessonMode.Online, null, [new(DayOfWeek.Monday, new TimeOnly(17, 0), 60)]));
        await CourseScenario.AssertErrorAsync(outside, HttpStatusCode.UnprocessableEntity, "booking.outside_availability");

        var badLength = await student.PostAsJsonAsync("/api/v1/learning/bookings", new CreateBookingRequest(
            course.CourseId, start, end, LessonMode.Online, null, [new(DayOfWeek.Sunday, new TimeOnly(17, 0), 90)]));
        Assert.Equal(HttpStatusCode.BadRequest, badLength.StatusCode);

        await RequestAsync(student, course.CourseId, Sunday);
        var again = await student.PostAsJsonAsync("/api/v1/learning/bookings", new CreateBookingRequest(
            course.CourseId, start, end, LessonMode.Online, null, [Tuesday]));
        await CourseScenario.AssertErrorAsync(again, HttpStatusCode.Conflict, "booking.already_requested");
    }

    [Fact]
    public async Task SecondApprovalForTheSameTime_Is409_AndLeavesNothingBehind()
    {
        var course = await CourseWithAvailabilityAsync();
        var (lina, _) = await StudentAsync();
        var (omar, omarId) = await StudentAsync();
        var first = await RequestAsync(lina, course.CourseId, Sunday);
        var second = await RequestAsync(omar, course.CourseId, Sunday, Tuesday);

        // Both pending: the teacher's list flags the clash.
        var pending = await course.TeacherClient.ReadOkAsync<List<BookingRequestDto>>(
            await course.TeacherClient.GetAsync("/api/v1/teacher/bookings?status=0"));
        Assert.True(pending.Single(item => item.Id == second.Id).Slots.Single(slot => slot.Day == DayOfWeek.Sunday).HasConflict);
        Assert.False(pending.Single(item => item.Id == second.Id).Slots.Single(slot => slot.Day == DayOfWeek.Tuesday).HasConflict);

        await course.TeacherClient.ReadOkAsync<BookingRequestDto>(await ApproveAsync(course.TeacherClient, first));
        await CourseScenario.AssertErrorAsync(await ApproveAsync(course.TeacherClient, second), HttpStatusCode.Conflict, "booking.slot_unavailable");

        // The whole approval rolled back: nothing reserved, no enrollment, still pending.
        Assert.Equal(0, await ReservationCountAsync(omarId));
        var omarEnrollments = await omar.ReadOkAsync<List<MyEnrollmentDto>>(await omar.GetAsync("/api/v1/learning/enrollments"));
        Assert.DoesNotContain(omarEnrollments, item => item.CourseId == course.CourseId);

        // Partial approval of the free slot works.
        var tuesdayOnly = await course.TeacherClient.ReadOkAsync<BookingRequestDto>(
            await ApproveAsync(course.TeacherClient, second, [second.Slots.Single(slot => slot.Day == DayOfWeek.Tuesday).Id]));
        Assert.Equal(4, tuesdayOnly.SessionCount);
        Assert.False(tuesdayOnly.Slots.Single(slot => slot.Day == DayOfWeek.Sunday).Approved);
    }

    [Fact]
    public async Task ParallelApprovals_ForTheSameTime_OnlyOneCommits()
    {
        var course = await CourseWithAvailabilityAsync();
        var (lina, linaId) = await StudentAsync();
        var (omar, omarId) = await StudentAsync();
        var first = await RequestAsync(lina, course.CourseId, Sunday);
        var second = await RequestAsync(omar, course.CourseId, Sunday);

        var responses = await Task.WhenAll(ApproveAsync(course.TeacherClient, first), ApproveAsync(course.TeacherClient, second));

        Assert.Single(responses, response => response.StatusCode == HttpStatusCode.OK);
        Assert.Single(responses, response => response.StatusCode == HttpStatusCode.Conflict);
        Assert.Equal(16, await ReservationCountAsync(linaId) + await ReservationCountAsync(omarId));
        Assert.Equal(16, await ReservationCountAsync(course.Teacher.User.Id));
    }

    [Fact]
    public async Task Sessions_CanBeCancelledAndRescheduled_WithTheGridStillEnforced()
    {
        var course = await CourseWithAvailabilityAsync();
        var (student, studentId) = await StudentAsync();
        var teacher = course.TeacherClient;
        await ApproveAsync(teacher, await RequestAsync(student, course.CourseId, Sunday, Tuesday));
        var sessions = (await teacher.ReadOkAsync<List<SessionDto>>(
                await teacher.GetAsync($"/api/v1/teacher/sessions?from={DateTime.UtcNow:O}&to={DateTime.UtcNow.AddDays(40):O}")))
            .OrderBy(session => session.StartUtc).ToList();
        var sunday = sessions.First(session => session.EndUtc - session.StartUtc == TimeSpan.FromHours(1));
        var tuesday = sessions.First(session => session.StartUtc > sunday.StartUtc);
        Assert.True(sunday.CanReschedule);

        // Moving Sunday's lesson onto Tuesday's lesson is refused by the reservation key.
        var clash = await teacher.PostAsJsonAsync($"/api/v1/teacher/sessions/{sunday.Id}/reschedule", new RescheduleSessionRequest(tuesday.StartUtc.AddMinutes(30), null));
        await CourseScenario.AssertErrorAsync(clash, HttpStatusCode.Conflict, "booking.slot_unavailable");

        // Moving it 30 minutes later overlaps only its own old cells, which is fine.
        var moved = await teacher.ReadOkAsync<SessionDto>(await teacher.PostAsJsonAsync(
            $"/api/v1/teacher/sessions/{sunday.Id}/reschedule", new RescheduleSessionRequest(sunday.StartUtc.AddMinutes(30), "Traffic")));
        Assert.Equal((SessionStatus.Rescheduled, sunday.StartUtc, sunday.StartUtc.AddMinutes(30)), (moved.Status, moved.OriginalStartUtc, moved.StartUtc));
        Assert.Equal(48, await ReservationCountAsync(studentId));

        // The student cancels a lesson more than a day ahead: its time is freed.
        var cancelled = await student.ReadOkAsync<SessionDto>(
            await student.PostAsJsonAsync($"/api/v1/learning/sessions/{tuesday.Id}/cancel", new CancelSessionRequest("Exam")));
        Assert.Equal(SessionStatus.Cancelled, cancelled.Status);
        Assert.False(cancelled.CanCancel);
        Assert.Equal(40, await ReservationCountAsync(studentId));

        // Someone else's session answers 404.
        var (other, _) = await StudentAsync();
        Assert.Equal(HttpStatusCode.NotFound, (await other.PostAsJsonAsync($"/api/v1/learning/sessions/{sunday.Id}/cancel", new CancelSessionRequest(null))).StatusCode);

        // Ending the weekly lesson cancels the rest of it.
        var ended = await student.ReadOkAsync<int>(await student.PostAsync($"/api/v1/learning/recurring-bookings/{sunday.RecurringBookingId}/end", null));
        Assert.Equal(4, ended);
        Assert.Equal(24, await ReservationCountAsync(studentId)); // the three remaining Tuesdays
    }

    [Fact]
    public async Task TimeOff_IsSkippedWhenSessionsAreCreated()
    {
        var course = await CourseWithAvailabilityAsync();
        var (student, _) = await StudentAsync();
        var (start, _) = Period();
        var firstSunday = start.AddDays(((int)DayOfWeek.Sunday - (int)start.DayOfWeek + 7) % 7);
        var dayStartUtc = TimeZoneInfo.ConvertTimeToUtc(firstSunday.ToDateTime(TimeOnly.MinValue), Amman);
        await course.TeacherClient.ReadOkAsync<TimeOffDto>(await course.TeacherClient.PostAsJsonAsync(
            "/api/v1/teacher/time-off", new TimeOffRequest(dayStartUtc, dayStartUtc.AddDays(1), "Holiday")));

        var approved = await course.TeacherClient.ReadOkAsync<BookingRequestDto>(
            await ApproveAsync(course.TeacherClient, await RequestAsync(student, course.CourseId, Sunday)));
        Assert.Equal(3, approved.SessionCount);
    }

    [Fact]
    public async Task TimeOff_CanCancelTheLessonsItCovers_AndThePreviewGivesFirstLessonTimes()
    {
        var course = await CourseWithAvailabilityAsync();
        var (student, studentId) = await StudentAsync();
        var (start, end) = Period();

        var preview = await student.ReadOkAsync<List<BookingSlotPreviewDto>>(await student.PostAsJsonAsync(
            "/api/v1/learning/bookings/preview",
            new CreateBookingRequest(course.CourseId, start, end, LessonMode.Online, null, [Sunday])));
        var firstSunday = start.AddDays(((int)DayOfWeek.Sunday - (int)start.DayOfWeek + 7) % 7);
        var expected = TimeZoneInfo.ConvertTimeToUtc(firstSunday.ToDateTime(new TimeOnly(17, 0)), Amman);
        Assert.Equal(expected, Assert.Single(preview).FirstStartUtc);

        var request = await RequestAsync(student, course.CourseId, Sunday);
        Assert.Equal(HttpStatusCode.OK, (await ApproveAsync(course.TeacherClient, request)).StatusCode);
        var reservations = await ReservationCountAsync(studentId);

        // Time off over the first Sunday lesson only.
        var timeOff = await course.TeacherClient.ReadOkAsync<TimeOffDto>(await course.TeacherClient.PostAsJsonAsync(
            "/api/v1/teacher/time-off",
            new TimeOffRequest(expected.AddHours(-1), expected.AddHours(2), "Conference", CancelCoveredLessons: true)));
        Assert.Equal(1, timeOff.CancelledLessons);
        Assert.Equal(reservations - 4, await ReservationCountAsync(studentId)); // a 1-hour lesson holds four 15-minute cells

        var sessions = await student.ReadOkAsync<List<SessionDto>>(await student.GetAsync(
            $"/api/v1/learning/sessions?from={DateTime.UtcNow:O}&to={DateTime.UtcNow.AddDays(40):O}"));
        var first = sessions.Single(session => session.StartUtc == expected);
        Assert.Equal(SessionStatus.Cancelled, first.Status);

        // Without the flag nothing is cancelled.
        var second = expected.AddDays(7);
        var kept = await course.TeacherClient.ReadOkAsync<TimeOffDto>(await course.TeacherClient.PostAsJsonAsync(
            "/api/v1/teacher/time-off", new TimeOffRequest(second.AddHours(-1), second.AddHours(2), null)));
        Assert.Equal(0, kept.CancelledLessons);
    }
}
