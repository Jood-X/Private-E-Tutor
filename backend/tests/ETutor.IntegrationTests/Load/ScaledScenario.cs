using System.Net.Http.Json;
using ETutor.Application.Assessments;
using ETutor.Application.Courses;
using ETutor.Application.Enrollments;
using ETutor.Application.Scheduling;
using ETutor.Domain.Assessments;
using ETutor.Domain.Content;
using ETutor.Domain.Scheduling;
using ETutor.IntegrationTests.Courses;
using ETutor.IntegrationTests.Infrastructure;
using ETutor.IntegrationTests.Users;

namespace ETutor.IntegrationTests.Load;

/// <summary>Sizes of a <see cref="ScaledScenario"/>; every list the hot endpoints return grows with them.</summary>
internal sealed record ScenarioSize(int Courses, int LessonsPerCourse, int Students, int Questions, int Bookings);

/// <summary>
/// One verified teacher with published courses (each lesson has a link), a published quiz in the first course,
/// approved students who finished the first course's lessons and took the quiz, and weekly lessons booked with the
/// teacher. Built through the real API (Phase 7b.3).
/// </summary>
internal sealed record ScaledScenario(
    HttpClient Teacher,
    Guid TeacherId,
    IReadOnlyList<Guid> CourseIds,
    IReadOnlyList<Guid> FirstCourseLessonIds,
    Guid QuizId,
    IReadOnlyList<(HttpClient Client, Guid Id)> Students)
{
    /// <summary>Booked lessons start on Sundays between 16:00 and 20:00 (one hour each), so at most 4 don't clash.</summary>
    public const int MaxBookings = 4;

    /// <param name="parallelism">How many students are set up at once (the load test uses more than one).</param>
    public static async Task<ScaledScenario> BuildAsync(ApiFactory factory, ScenarioSize size, int parallelism = 1)
    {
        var teacherAuth = await factory.VerifiedTeacherAsync();
        var teacher = factory.Authorized(teacherAuth.AccessToken);
        await teacher.ReadOkAsync<TeacherAvailabilityDto>(await teacher.PutAsJsonAsync(
            "/api/v1/teacher/availability",
            new AvailabilityRequest([new(DayOfWeek.Sunday, new TimeOnly(16, 0), new TimeOnly(20, 0))])));

        List<Guid> courseIds = [];
        List<Guid> firstLessons = [];
        for (var c = 0; c < size.Courses; c++)
        {
            var (courseId, lessonIds) = await PublishedCourseAsync(teacher, $"Course {c + 1}", size.LessonsPerCourse);
            courseIds.Add(courseId);
            if (c == 0)
            {
                firstLessons.AddRange(lessonIds);
            }
        }

        var (quizId, questions) = await PublishedQuizAsync(teacher, courseIds[0], size.Questions);

        var students = new (HttpClient, Guid)[size.Students];
        await Parallel.ForEachAsync(
            Enumerable.Range(0, size.Students),
            new ParallelOptions { MaxDegreeOfParallelism = parallelism },
            async (s, cancellationToken) =>
            {
                var auth = await factory.CreateClient().RegisterStudentAsync();
                var student = factory.Authorized(auth.AccessToken);
                foreach (var courseId in courseIds)
                {
                    var request = await student.ReadOkAsync<MyEnrollmentDto>(
                        await student.PostAsJsonAsync($"/api/v1/courses/{courseId}/enrollments", new EnrollmentRequest(null), cancellationToken));
                    await teacher.ReadOkAsync<TeacherEnrollmentDto>(
                        await teacher.PostAsJsonAsync($"/api/v1/teacher/enrollments/{request.Id}/approve", new DecisionRequest(null), cancellationToken));
                }

                foreach (var lessonId in firstLessons)
                {
                    await student.PostAsync($"/api/v1/learning/lessons/{lessonId}/open", null, cancellationToken);
                }

                await TakeQuizAsync(student, quizId, questions);
                if (s < Math.Min(size.Bookings, MaxBookings))
                {
                    await BookAsync(student, teacher, courseIds[0], new TimeOnly(16 + s, 0));
                }

                students[s] = (student, auth.User.Id);
            });

        return new ScaledScenario(teacher, teacherAuth.User.Id, courseIds, firstLessons, quizId, students);
    }

    private static async Task<(Guid CourseId, List<Guid> LessonIds)> PublishedCourseAsync(HttpClient teacher, string title, int lessons)
    {
        var course = await teacher.ReadOkAsync<TeacherCourseDto>(await teacher.PostAsJsonAsync(
            "/api/v1/teacher/courses", CourseScenario.NewCourse() with { Title = title }));
        var withUnit = await teacher.ReadOkAsync<TeacherCourseDto>(
            await teacher.PostAsJsonAsync($"/api/v1/teacher/courses/{course.Id}/units", new UnitRequest("Unit 1", "")));
        var unitId = withUnit.Units.Single().Id;

        List<Guid> lessonIds = [];
        for (var l = 0; l < lessons; l++)
        {
            var updated = await teacher.ReadOkAsync<TeacherCourseDto>(await teacher.PostAsJsonAsync(
                $"/api/v1/teacher/units/{unitId}/lessons", new LessonRequest($"Lesson {l + 1}", "Summary", "Notes", 20)));
            var lessonId = updated.Units.Single().Lessons[^1].Id;
            await teacher.ReadOkAsync<LessonDetailDto>(await teacher.PostAsJsonAsync(
                $"/api/v1/teacher/lessons/{lessonId}/resources/link", new LinkResourceRequest("Reading", "https://example.com/reading", false)));
            await teacher.ReadOkAsync<TeacherCourseDto>(await teacher.PutAsJsonAsync(
                $"/api/v1/teacher/lessons/{lessonId}/status", new ChangeStatusRequest(ContentStatus.Published)));
            lessonIds.Add(lessonId);
        }

        await teacher.ReadOkAsync<TeacherCourseDto>(await teacher.PutAsJsonAsync($"/api/v1/teacher/units/{unitId}/status", new ChangeStatusRequest(ContentStatus.Published)));
        await teacher.ReadOkAsync<TeacherCourseDto>(await teacher.PutAsJsonAsync($"/api/v1/teacher/courses/{course.Id}/status", new ChangeStatusRequest(ContentStatus.Published)));
        return (course.Id, lessonIds);
    }

    private static async Task<(Guid QuizId, List<QuestionDto> Questions)> PublishedQuizAsync(HttpClient teacher, Guid courseId, int count)
    {
        var topic = await teacher.ReadOkAsync<TopicDto>(await teacher.PostAsJsonAsync($"/api/v1/teacher/courses/{courseId}/topics", new TopicRequest("Forces")));
        List<QuestionDto> questions = [];
        for (var q = 0; q < count; q++)
        {
            questions.Add(await teacher.ReadOkAsync<QuestionDto>(await teacher.PostAsJsonAsync(
                $"/api/v1/teacher/courses/{courseId}/questions",
                new QuestionRequest(
                    QuestionType.SingleChoice, $"Question {q + 1}", null, 1m, Difficulty.Medium, topic.Id, null, null,
                    [new("Right", true), new("Wrong", false), new("Also wrong", false)]))));
        }

        var quiz = await teacher.ReadOkAsync<TeacherAssessmentDto>(await teacher.PostAsJsonAsync(
            $"/api/v1/teacher/courses/{courseId}/assessments",
            new AssessmentRequest(
                AssessmentKind.Quiz, "Check", string.Empty, null, null, null, null, null, null,
                ShuffleQuestions: false, ShuffleOptions: false, ReviewPolicy.AfterSubmit, AttemptScoring.Highest, null)));
        await teacher.ReadOkAsync<TeacherAssessmentDto>(await teacher.PutAsJsonAsync(
            $"/api/v1/teacher/assessments/{quiz.Id}/questions",
            new AssessmentQuestionsRequest([.. questions.Select(question => new AssessmentQuestionRequest(question.Id, null))])));
        await teacher.ReadOkAsync<TeacherAssessmentDto>(await teacher.PutAsJsonAsync(
            $"/api/v1/teacher/assessments/{quiz.Id}/status", new ChangeStatusRequest(ContentStatus.Published)));
        return (quiz.Id, questions);
    }

    private static async Task TakeQuizAsync(HttpClient student, Guid quizId, List<QuestionDto> questions)
    {
        var attempt = await student.ReadOkAsync<AttemptDto>(await student.PostAsync($"/api/v1/learning/assessments/{quizId}/attempts", null));
        foreach (var (question, index) in questions.Select((question, index) => (question, index)))
        {
            await student.ReadOkAsync<AttemptDto>(await student.PutAsJsonAsync(
                $"/api/v1/learning/attempts/{attempt.Id}/answers/{question.Id}",
                new AnswerRequest([question.Options.First(option => option.IsCorrect == (index % 2 == 0)).Id])));
        }

        await student.ReadOkAsync<AttemptDto>(await student.PostAsync($"/api/v1/learning/attempts/{attempt.Id}/submit", null));
    }

    private static async Task BookAsync(HttpClient student, HttpClient teacher, Guid courseId, TimeOnly start)
    {
        var amman = TimeZoneInfo.FindSystemTimeZoneById("Asia/Amman");
        var today = DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, amman));
        var request = await student.ReadOkAsync<BookingRequestDto>(await student.PostAsJsonAsync(
            "/api/v1/learning/bookings",
            new CreateBookingRequest(courseId, today.AddDays(7), today.AddDays(7 + 27), LessonMode.Online, null, [new(DayOfWeek.Sunday, start, 60)])));
        await teacher.ReadOkAsync<BookingRequestDto>(await teacher.PostAsJsonAsync(
            $"/api/v1/teacher/bookings/{request.Id}/approve",
            new ApproveBookingRequest([.. request.Slots.Select(slot => slot.Id)], "https://meet.example.com/abc", null, null)));
    }
}
