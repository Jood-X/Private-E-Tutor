using System.Net;
using System.Net.Http.Json;
using ETutor.Application.Assessments;
using ETutor.Application.Courses;
using ETutor.Application.Enrollments;
using ETutor.Domain.Assessments;
using ETutor.Domain.Content;
using ETutor.Infrastructure.Persistence;
using ETutor.IntegrationTests.Infrastructure;
using ETutor.IntegrationTests.Users;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace ETutor.IntegrationTests.Courses;

[Collection(ApiTestGroup.Name)]
public sealed class AssessmentTests(ApiFactory factory)
{
    private sealed record Quiz(PublishedCourse Course, HttpClient Student, Guid EnrollmentId, Guid AssessmentId, IReadOnlyList<QuestionDto> Questions);

    private static QuestionRequest Single(string stem, int correct = 0, decimal points = 1m) => new(
        QuestionType.SingleChoice, stem, "Because physics.", points, Difficulty.Medium, null, null, null,
        [.. Enumerable.Range(0, 4).Select(index => new OptionRequest($"Option {index}", index == correct))]);

    private static QuestionRequest Multiple(string stem) => new(
        QuestionType.MultipleChoice, stem, null, 2m, Difficulty.Hard, null, null, null,
        [new("A", true), new("B", true), new("C", false)]);

    private static QuestionRequest TrueFalse(string stem) => new(
        QuestionType.TrueFalse, stem, null, 1m, Difficulty.Easy, null, null, null, [new("True", true), new("False", false)]);

    private static AssessmentRequest Settings(
        ReviewPolicy review = ReviewPolicy.AfterSubmit, byte? maxAttempts = null, short? timeLimit = null, decimal? passing = 50m) => new(
        AssessmentKind.Quiz, "Forces quiz", "Answer all questions.", null, null, timeLimit, null, null, maxAttempts,
        ShuffleQuestions: false, ShuffleOptions: true, review, AttemptScoring.Highest, passing);

    private static async Task<QuestionDto> CreateQuestionAsync(HttpClient teacher, Guid courseId, QuestionRequest request) =>
        await teacher.ReadOkAsync<QuestionDto>(await teacher.PostAsJsonAsync($"/api/v1/teacher/courses/{courseId}/questions", request));

    /// <summary>A published quiz (single 1 pt, multiple 2 pts, true/false 1 pt) and an approved student.</summary>
    private async Task<Quiz> PublishedQuizAsync(AssessmentRequest? settings = null)
    {
        var course = await factory.PublishedCourseAsync();
        var teacher = course.TeacherClient;
        List<QuestionDto> questions =
        [
            await CreateQuestionAsync(teacher, course.CourseId, Single("Unit of force?")),
            await CreateQuestionAsync(teacher, course.CourseId, Multiple("Vectors?")),
            await CreateQuestionAsync(teacher, course.CourseId, TrueFalse("Mass is a vector.")),
        ];
        var assessment = await teacher.ReadOkAsync<TeacherAssessmentDto>(
            await teacher.PostAsJsonAsync($"/api/v1/teacher/courses/{course.CourseId}/assessments", settings ?? Settings()));
        await teacher.ReadOkAsync<TeacherAssessmentDto>(await teacher.PutAsJsonAsync(
            $"/api/v1/teacher/assessments/{assessment.Id}/questions",
            new AssessmentQuestionsRequest([.. questions.Select(question => new AssessmentQuestionRequest(question.Id, null))])));
        await teacher.ReadOkAsync<TeacherAssessmentDto>(await teacher.PutAsJsonAsync(
            $"/api/v1/teacher/assessments/{assessment.Id}/status", new ChangeStatusRequest(ContentStatus.Published)));

        var student = factory.Authorized((await factory.CreateClient().RegisterStudentAsync()).AccessToken);
        var enrollment = await student.ReadOkAsync<MyEnrollmentDto>(
            await student.PostAsJsonAsync($"/api/v1/courses/{course.CourseId}/enrollments", new EnrollmentRequest(null)));
        await teacher.ReadOkAsync<TeacherEnrollmentDto>(
            await teacher.PostAsJsonAsync($"/api/v1/teacher/enrollments/{enrollment.Id}/approve", new DecisionRequest(null)));
        return new Quiz(course, student, enrollment.Id, assessment.Id, questions);
    }

    private static Task<HttpResponseMessage> StartAsync(Quiz quiz) => quiz.Student.PostAsync($"/api/v1/learning/assessments/{quiz.AssessmentId}/attempts", null);

    private static Task<HttpResponseMessage> AnswerAsync(HttpClient student, Guid attemptId, Guid questionId, params Guid[] options) =>
        student.PutAsJsonAsync($"/api/v1/learning/attempts/{attemptId}/answers/{questionId}", new AnswerRequest(options));

    private static Guid[] Correct(QuestionDto question) => [.. question.Options.Where(option => option.IsCorrect).Select(option => option.Id)];

    private static Guid[] Wrong(QuestionDto question) => [question.Options.First(option => !option.IsCorrect).Id];

    [Fact]
    public async Task FullFlow_TheAnswerKeyStaysHiddenUntilSubmit_ThenTheServerScoresIt()
    {
        var quiz = await PublishedQuizAsync();

        var listed = Assert.Single(await quiz.Student.ReadOkAsync<List<StudentAssessmentDto>>(
            await quiz.Student.GetAsync($"/api/v1/learning/courses/{quiz.Course.CourseId}/assessments")));
        Assert.Equal((3, 4m, true, 0), (listed.QuestionCount, listed.MaxPoints, listed.CanStart, listed.AttemptsUsed));

        var started = await StartAsync(quiz);
        Assert.Contains("no-store", started.Headers.CacheControl!.ToString(), StringComparison.Ordinal);
        var attempt = await quiz.Student.ReadOkAsync<AttemptDto>(started);
        Assert.Equal(AttemptStatus.InProgress, attempt.Status);
        Assert.All(attempt.Questions, question =>
        {
            Assert.Null(question.Explanation);
            Assert.Null(question.IsCorrect);
            Assert.All(question.Options, option => Assert.Null(option.IsCorrect));
        });
        Assert.Null(attempt.Score);

        var (single, multiple, trueFalse) = (quiz.Questions[0], quiz.Questions[1], quiz.Questions[2]);
        await quiz.Student.ReadOkAsync<AttemptDto>(await AnswerAsync(quiz.Student, attempt.Id, single.Id, Correct(single)));
        await quiz.Student.ReadOkAsync<AttemptDto>(await AnswerAsync(quiz.Student, attempt.Id, multiple.Id, Correct(multiple)[0])); // half → 0
        var saved = await quiz.Student.ReadOkAsync<AttemptDto>(await AnswerAsync(quiz.Student, attempt.Id, trueFalse.Id, Wrong(trueFalse)));
        Assert.Equal(Correct(single), saved.Questions.Single(question => question.QuestionId == single.Id).SelectedOptionIds);

        var result = await quiz.Student.ReadOkAsync<AttemptDto>(await quiz.Student.PostAsync($"/api/v1/learning/attempts/{attempt.Id}/submit", null));
        Assert.Equal((AttemptStatus.Submitted, 1m, 4m, 25m, false, true), (result.Status, result.Score, result.MaxScore, result.Percent, result.Passed, result.ReviewAvailable));
        var reviewed = result.Questions.Single(question => question.QuestionId == single.Id);
        Assert.Equal((true, 1m, "Because physics."), (reviewed.IsCorrect, reviewed.PointsAwarded, reviewed.Explanation));
        Assert.Equal(1, reviewed.Options.Count(option => option.IsCorrect == true));

        // The teacher sees the counted score; the student's day records the submission.
        var results = await quiz.Course.TeacherClient.ReadOkAsync<List<AssessmentResultDto>>(
            await quiz.Course.TeacherClient.GetAsync($"/api/v1/teacher/assessments/{quiz.AssessmentId}/results"));
        Assert.Equal((1, 1m, 25m, false), (results.Single().SubmittedAttempts, results.Single().CountedScore, results.Single().Percent, results.Single().Passed));
        await using var scope = factory.Services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        Assert.Equal(1, (await db.DailyActivity.SingleAsync(day => day.EnrollmentId == quiz.EnrollmentId)).AttemptsSubmitted);
    }

    [Fact]
    public async Task ReviewPolicyNever_ShowsTheScoreButNeverTheAnswers()
    {
        var quiz = await PublishedQuizAsync(Settings(review: ReviewPolicy.Never));
        var attempt = await quiz.Student.ReadOkAsync<AttemptDto>(await StartAsync(quiz));
        await AnswerAsync(quiz.Student, attempt.Id, quiz.Questions[0].Id, Correct(quiz.Questions[0]));

        var result = await quiz.Student.ReadOkAsync<AttemptDto>(await quiz.Student.PostAsync($"/api/v1/learning/attempts/{attempt.Id}/submit", null));

        Assert.Equal((1m, false), (result.Score, result.ReviewAvailable));
        Assert.All(result.Questions, question =>
        {
            Assert.Null(question.IsCorrect);
            Assert.Null(question.PointsAwarded);
            Assert.All(question.Options, option => Assert.Null(option.IsCorrect));
        });
    }

    [Fact]
    public async Task StartingTwiceResumes_AndAttemptLimitsHold()
    {
        var quiz = await PublishedQuizAsync(Settings(maxAttempts: 1));

        var first = await quiz.Student.ReadOkAsync<AttemptDto>(await StartAsync(quiz));
        var again = await quiz.Student.ReadOkAsync<AttemptDto>(await StartAsync(quiz));
        Assert.Equal(first.Id, again.Id);
        Assert.Equal(
            first.Questions.Select(question => string.Join(',', question.Options.Select(option => option.Id))),
            again.Questions.Select(question => string.Join(',', question.Options.Select(option => option.Id)))); // same shuffle

        await quiz.Student.PostAsync($"/api/v1/learning/attempts/{first.Id}/submit", null);
        var resubmit = await quiz.Student.ReadOkAsync<AttemptDto>(await quiz.Student.PostAsync($"/api/v1/learning/attempts/{first.Id}/submit", null));
        Assert.Equal(AttemptStatus.Submitted, resubmit.Status);
        await CourseScenario.AssertErrorAsync(await StartAsync(quiz), HttpStatusCode.UnprocessableEntity, "assessment.no_attempts_left");
        await CourseScenario.AssertErrorAsync(
            await AnswerAsync(quiz.Student, first.Id, quiz.Questions[0].Id, Correct(quiz.Questions[0])),
            HttpStatusCode.UnprocessableEntity, "assessment.attempt_closed");
    }

    [Fact]
    public async Task AfterTheDeadline_AnswersAreRefused_AndTheAttemptSubmitsItself()
    {
        var quiz = await PublishedQuizAsync(Settings(timeLimit: 10));
        var attempt = await quiz.Student.ReadOkAsync<AttemptDto>(await StartAsync(quiz));
        Assert.NotNull(attempt.DeadlineAtUtc);
        await AnswerAsync(quiz.Student, attempt.Id, quiz.Questions[0].Id, Correct(quiz.Questions[0]));

        await using (var scope = factory.Services.CreateAsyncScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
            await db.Attempts.Where(item => item.Id == attempt.Id)
                .ExecuteUpdateAsync(setters => setters.SetProperty(item => item.DeadlineAtUtc, DateTime.UtcNow.AddMinutes(-2)));
        }

        await CourseScenario.AssertErrorAsync(
            await AnswerAsync(quiz.Student, attempt.Id, quiz.Questions[2].Id, Correct(quiz.Questions[2])),
            HttpStatusCode.UnprocessableEntity, "assessment.time_up");
        var closed = await quiz.Student.ReadOkAsync<AttemptDto>(await quiz.Student.GetAsync($"/api/v1/learning/attempts/{attempt.Id}"));
        Assert.Equal((AttemptStatus.AutoSubmitted, 1m), (closed.Status, closed.Score)); // the answer saved in time counts
    }

    [Fact]
    public async Task InvalidAnswers_AreRefused()
    {
        var quiz = await PublishedQuizAsync();
        var attempt = await quiz.Student.ReadOkAsync<AttemptDto>(await StartAsync(quiz));
        var single = quiz.Questions[0];

        await CourseScenario.AssertErrorAsync(
            await AnswerAsync(quiz.Student, attempt.Id, single.Id, single.Options[0].Id, single.Options[1].Id),
            HttpStatusCode.BadRequest, "assessment.invalid_answer");
        await CourseScenario.AssertErrorAsync(
            await AnswerAsync(quiz.Student, attempt.Id, single.Id, quiz.Questions[1].Options[0].Id),
            HttpStatusCode.BadRequest, "assessment.invalid_answer");
    }

    [Fact]
    public async Task EditingAQuestionAlreadyGiven_CreatesACopy_TheAttemptKeepsTheOriginal()
    {
        var quiz = await PublishedQuizAsync();
        var original = quiz.Questions[0];
        var attempt = await quiz.Student.ReadOkAsync<AttemptDto>(await StartAsync(quiz));
        var teacher = quiz.Course.TeacherClient;

        // A draft that also uses the question picks up the copy.
        var draft = await teacher.ReadOkAsync<TeacherAssessmentDto>(
            await teacher.PostAsJsonAsync($"/api/v1/teacher/courses/{quiz.Course.CourseId}/assessments", Settings()));
        await teacher.PutAsJsonAsync($"/api/v1/teacher/assessments/{draft.Id}/questions",
            new AssessmentQuestionsRequest([new AssessmentQuestionRequest(original.Id, 3m)]));

        var edited = await teacher.ReadOkAsync<QuestionDto>(
            await teacher.PutAsJsonAsync($"/api/v1/teacher/questions/{original.Id}", Single("Unit of force (SI)?", correct: 2)));

        Assert.NotEqual(original.Id, edited.Id);
        Assert.Equal(QuestionStatus.Retired, (await teacher.ReadOkAsync<QuestionDto>(await teacher.GetAsync($"/api/v1/teacher/questions/{original.Id}"))).Status);
        var draftNow = await teacher.ReadOkAsync<TeacherAssessmentDto>(await teacher.GetAsync($"/api/v1/teacher/assessments/{draft.Id}"));
        Assert.Equal((edited.Id, 3m), (draftNow.Questions.Single().Question.Id, draftNow.Questions.Single().Points));
        var published = await teacher.ReadOkAsync<TeacherAssessmentDto>(await teacher.GetAsync($"/api/v1/teacher/assessments/{quiz.AssessmentId}"));
        Assert.Contains(published.Questions, item => item.Question.Id == original.Id);
        var resumed = await quiz.Student.ReadOkAsync<AttemptDto>(await quiz.Student.GetAsync($"/api/v1/learning/attempts/{attempt.Id}"));
        Assert.Equal("Unit of force?", resumed.Questions.Single(question => question.QuestionId == original.Id).Stem);
    }

    [Fact]
    public async Task TeacherRules_PublishNeedsQuestions_PublishedListIsFrozen_AttemptsBlockDraft()
    {
        var quiz = await PublishedQuizAsync();
        var teacher = quiz.Course.TeacherClient;

        var empty = await teacher.ReadOkAsync<TeacherAssessmentDto>(
            await teacher.PostAsJsonAsync($"/api/v1/teacher/courses/{quiz.Course.CourseId}/assessments", Settings()));
        await CourseScenario.AssertErrorAsync(
            await teacher.PutAsJsonAsync($"/api/v1/teacher/assessments/{empty.Id}/status", new ChangeStatusRequest(ContentStatus.Published)),
            HttpStatusCode.UnprocessableEntity, "assessment.no_questions");
        await CourseScenario.AssertErrorAsync(
            await teacher.PutAsJsonAsync($"/api/v1/teacher/assessments/{quiz.AssessmentId}/questions", new AssessmentQuestionsRequest([])),
            HttpStatusCode.UnprocessableEntity, "assessment.not_draft");

        await StartAsync(quiz);
        await CourseScenario.AssertErrorAsync(
            await teacher.PutAsJsonAsync($"/api/v1/teacher/assessments/{quiz.AssessmentId}/status", new ChangeStatusRequest(ContentStatus.Draft)),
            HttpStatusCode.UnprocessableEntity, "assessment.has_attempts");
        await CourseScenario.AssertErrorAsync(
            await teacher.PostAsJsonAsync($"/api/v1/teacher/courses/{quiz.Course.CourseId}/questions",
                Single("Two right answers?") with { Options = [new("A", true), new("B", true)] }),
            HttpStatusCode.BadRequest, "assessment.invalid_options");
    }

    [Fact]
    public async Task OnlyTheOwnerTeacherAndApprovedStudentsGetIn()
    {
        var quiz = await PublishedQuizAsync();
        var otherTeacher = factory.Authorized((await factory.VerifiedTeacherAsync()).AccessToken);
        var stranger = factory.Authorized((await factory.CreateClient().RegisterStudentAsync()).AccessToken);
        var attempt = await quiz.Student.ReadOkAsync<AttemptDto>(await StartAsync(quiz));

        Assert.Equal(HttpStatusCode.NotFound, (await otherTeacher.GetAsync($"/api/v1/teacher/assessments/{quiz.AssessmentId}")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await otherTeacher.GetAsync($"/api/v1/teacher/questions/{quiz.Questions[0].Id}")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.GetAsync($"/api/v1/learning/courses/{quiz.Course.CourseId}/assessments")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.PostAsync($"/api/v1/learning/assessments/{quiz.AssessmentId}/attempts", null)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await stranger.GetAsync($"/api/v1/learning/attempts/{attempt.Id}")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await quiz.Course.TeacherClient.PostAsync($"/api/v1/learning/assessments/{quiz.AssessmentId}/attempts", null)).StatusCode);
    }

    [Fact]
    public async Task DeletingADraftLesson_KeepsItsQuestionsInTheBank_Unattached()
    {
        var course = await factory.PublishedCourseAsync();
        var teacher = course.TeacherClient;
        var outline = await teacher.ReadOkAsync<TeacherCourseDto>(await teacher.PostAsJsonAsync(
            $"/api/v1/teacher/units/{course.UnitId}/lessons", new LessonRequest("Draft lesson", "", "", null)));
        var draftLessonId = outline.Units.Single().Lessons.Single(lesson => lesson.Title == "Draft lesson").Id;
        var question = await CreateQuestionAsync(teacher, course.CourseId, Single("Attached?") with { UnitId = course.UnitId, LessonId = draftLessonId });

        await teacher.ReadOkAsync<TeacherCourseDto>(await teacher.DeleteAsync($"/api/v1/teacher/lessons/{draftLessonId}"));

        var kept = await teacher.ReadOkAsync<QuestionDto>(await teacher.GetAsync($"/api/v1/teacher/questions/{question.Id}"));
        Assert.Equal((QuestionStatus.Active, (Guid?)null, (Guid?)course.UnitId), (kept.Status, kept.LessonId, kept.UnitId));
    }

    [Fact]
    public async Task AQuizAttachedToALesson_MustBePassedBeforeTheLessonCompletes()
    {
        var course = await factory.PublishedCourseAsync();
        var teacher = course.TeacherClient;
        var question = await CreateQuestionAsync(teacher, course.CourseId, Single("Unit of force?"));
        var settings = new AssessmentRequest(
            AssessmentKind.Quiz, "Lesson check", "", course.UnitId, course.LessonId, null, null, null, null,
            ShuffleQuestions: false, ShuffleOptions: false, ReviewPolicy.AfterSubmit, AttemptScoring.Highest, PassingPercent: 50m);
        var assessment = await teacher.ReadOkAsync<TeacherAssessmentDto>(
            await teacher.PostAsJsonAsync($"/api/v1/teacher/courses/{course.CourseId}/assessments", settings));
        await teacher.ReadOkAsync<TeacherAssessmentDto>(await teacher.PutAsJsonAsync(
            $"/api/v1/teacher/assessments/{assessment.Id}/questions",
            new AssessmentQuestionsRequest([new AssessmentQuestionRequest(question.Id, null)])));
        await teacher.ReadOkAsync<TeacherAssessmentDto>(await teacher.PutAsJsonAsync(
            $"/api/v1/teacher/assessments/{assessment.Id}/status", new ChangeStatusRequest(ContentStatus.Published)));
        var lesson = await teacher.ReadOkAsync<LessonDetailDto>(await teacher.PostAsJsonAsync(
            $"/api/v1/teacher/lessons/{course.LessonId}/resources/link", new LinkResourceRequest("Reading", "https://example.com/reading", true)));

        var student = factory.Authorized((await factory.CreateClient().RegisterStudentAsync()).AccessToken);
        var enrollment = await student.ReadOkAsync<MyEnrollmentDto>(
            await student.PostAsJsonAsync($"/api/v1/courses/{course.CourseId}/enrollments", new EnrollmentRequest(null)));
        await teacher.ReadOkAsync<TeacherEnrollmentDto>(
            await teacher.PostAsJsonAsync($"/api/v1/teacher/enrollments/{enrollment.Id}/approve", new DecisionRequest(null)));

        var opened = await student.ReadOkAsync<ETutor.Application.Progress.LessonProgressDto>(
            await student.PostAsync($"/api/v1/learning/lessons/{course.LessonId}/open", null));
        var listed = Assert.Single(opened.Quizzes);
        Assert.Equal((assessment.Id, false), (listed.AssessmentId, listed.Done));

        // The lesson has requirements, so it can't simply be marked done.
        var markDone = await student.PostAsync($"/api/v1/learning/lessons/{course.LessonId}/complete", null);
        Assert.Equal(HttpStatusCode.UnprocessableEntity, markDone.StatusCode);

        var afterReading = await student.ReadOkAsync<ETutor.Application.Progress.LessonProgressDto>(
            await student.PostAsync($"/api/v1/learning/resources/{lesson.Resources.Single().Id}/complete", null));
        Assert.NotEqual(ETutor.Domain.Progress.LessonProgressStatus.Completed, afterReading.Status);

        async Task SubmitAsync(Guid[] options)
        {
            var attempt = await student.ReadOkAsync<AttemptDto>(
                await student.PostAsync($"/api/v1/learning/assessments/{assessment.Id}/attempts", null));
            await student.ReadOkAsync<AttemptDto>(await AnswerAsync(student, attempt.Id, question.Id, options));
            await student.ReadOkAsync<AttemptDto>(await student.PostAsync($"/api/v1/learning/attempts/{attempt.Id}/submit", null));
        }

        await SubmitAsync(Wrong(question)); // 0 % is below the 50 % pass mark
        var failed = await student.ReadOkAsync<ETutor.Application.Progress.LessonProgressDto>(
            await student.PostAsync($"/api/v1/learning/lessons/{course.LessonId}/open", null));
        Assert.NotEqual(ETutor.Domain.Progress.LessonProgressStatus.Completed, failed.Status);

        await SubmitAsync(Correct(question));
        var passed = await student.ReadOkAsync<ETutor.Application.Progress.LessonProgressDto>(
            await student.PostAsync($"/api/v1/learning/lessons/{course.LessonId}/open", null));
        Assert.Equal(ETutor.Domain.Progress.LessonProgressStatus.Completed, passed.Status);
        Assert.True(Assert.Single(passed.Quizzes).Done);
    }

    [Fact]
    public async Task Topics_CanBeRenamed_ButNotToANameTheCourseAlreadyUses()
    {
        var course = await factory.PublishedCourseAsync();
        var teacher = course.TeacherClient;
        var forces = await teacher.ReadOkAsync<TopicDto>(
            await teacher.PostAsJsonAsync($"/api/v1/teacher/courses/{course.CourseId}/topics", new TopicRequest("Forces")));
        await teacher.ReadOkAsync<TopicDto>(
            await teacher.PostAsJsonAsync($"/api/v1/teacher/courses/{course.CourseId}/topics", new TopicRequest("Energy")));

        var renamed = await teacher.ReadOkAsync<TopicDto>(
            await teacher.PutAsJsonAsync($"/api/v1/teacher/topics/{forces.Id}", new TopicRequest("Newton's laws")));
        Assert.Equal("Newton's laws", renamed.Name);

        await CourseScenario.AssertErrorAsync(
            await teacher.PutAsJsonAsync($"/api/v1/teacher/topics/{forces.Id}", new TopicRequest("Energy")),
            HttpStatusCode.Conflict, "assessment.topic_exists");
        var stranger = await factory.PublishedCourseAsync();
        Assert.Equal(HttpStatusCode.NotFound,
            (await stranger.TeacherClient.PutAsJsonAsync($"/api/v1/teacher/topics/{forces.Id}", new TopicRequest("Mine"))).StatusCode);
    }
}
