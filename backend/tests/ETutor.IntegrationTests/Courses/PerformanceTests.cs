using System.Net;
using System.Net.Http.Json;
using ETutor.Application.Assessments;
using ETutor.Application.Courses;
using ETutor.Application.Enrollments;
using ETutor.Domain.Assessments;
using ETutor.Domain.Content;
using ETutor.IntegrationTests.Infrastructure;
using ETutor.IntegrationTests.Users;

namespace ETutor.IntegrationTests.Courses;

[Collection(ApiTestGroup.Name)]
public sealed class PerformanceTests(ApiFactory factory)
{
    private sealed record Scenario(
        PublishedCourse Course,
        Guid ForcesId,
        Guid EnergyId,
        IReadOnlyList<QuestionDto> Forces,
        IReadOnlyList<QuestionDto> Energy,
        QuestionDto UnitOnly,
        Guid AssessmentId);

    private static QuestionRequest Single(string stem, Guid? topicId, decimal points = 1m, Guid? unitId = null) => new(
        QuestionType.SingleChoice, stem, null, points, Difficulty.Medium, topicId, unitId, null,
        [new("Right", true), new("Wrong", false), new("Also wrong", false)]);

    private static async Task<QuestionDto> CreateQuestionAsync(HttpClient teacher, Guid courseId, QuestionRequest request) =>
        await teacher.ReadOkAsync<QuestionDto>(await teacher.PostAsJsonAsync($"/api/v1/teacher/courses/{courseId}/questions", request));

    private static async Task<Guid> CreateTopicAsync(HttpClient teacher, Guid courseId, string name) =>
        (await teacher.ReadOkAsync<TopicDto>(await teacher.PostAsJsonAsync($"/api/v1/teacher/courses/{courseId}/topics", new TopicRequest(name)))).Id;

    /// <summary>
    /// A published quiz with three 1-point Forces questions, Energy questions worth 2, 1 and 1 points, and one question
    /// tagged only with the course's unit.
    /// </summary>
    private async Task<Scenario> PublishedQuizAsync()
    {
        var course = await factory.PublishedCourseAsync();
        var teacher = course.TeacherClient;
        var forcesId = await CreateTopicAsync(teacher, course.CourseId, "Forces");
        var energyId = await CreateTopicAsync(teacher, course.CourseId, "Energy");
        List<QuestionDto> forces = [];
        for (var index = 1; index <= 3; index++)
        {
            forces.Add(await CreateQuestionAsync(teacher, course.CourseId, Single($"Forces {index}", forcesId)));
        }

        List<QuestionDto> energy =
        [
            await CreateQuestionAsync(teacher, course.CourseId, Single("Energy 1", energyId, 2m)),
            await CreateQuestionAsync(teacher, course.CourseId, Single("Energy 2", energyId)),
            await CreateQuestionAsync(teacher, course.CourseId, Single("Energy 3", energyId)),
        ];
        var unitOnly = await CreateQuestionAsync(teacher, course.CourseId, Single("Unit question", null, unitId: course.UnitId));

        var assessment = await teacher.ReadOkAsync<TeacherAssessmentDto>(await teacher.PostAsJsonAsync(
            $"/api/v1/teacher/courses/{course.CourseId}/assessments",
            new AssessmentRequest(
                AssessmentKind.Quiz, "Mechanics check", string.Empty, null, null, null, null, null, null,
                ShuffleQuestions: false, ShuffleOptions: false, ReviewPolicy.AfterSubmit, AttemptScoring.Highest, null)));
        await teacher.ReadOkAsync<TeacherAssessmentDto>(await teacher.PutAsJsonAsync(
            $"/api/v1/teacher/assessments/{assessment.Id}/questions",
            new AssessmentQuestionsRequest([.. forces.Concat(energy).Append(unitOnly).Select(question => new AssessmentQuestionRequest(question.Id, null))])));
        await teacher.ReadOkAsync<TeacherAssessmentDto>(await teacher.PutAsJsonAsync(
            $"/api/v1/teacher/assessments/{assessment.Id}/status", new ChangeStatusRequest(ContentStatus.Published)));
        return new Scenario(course, forcesId, energyId, forces, energy, unitOnly, assessment.Id);
    }

    private async Task<(HttpClient Client, Guid Id)> ApprovedStudentAsync(PublishedCourse course)
    {
        var auth = await factory.CreateClient().RegisterStudentAsync();
        var student = factory.Authorized(auth.AccessToken);
        var request = await student.ReadOkAsync<MyEnrollmentDto>(
            await student.PostAsJsonAsync($"/api/v1/courses/{course.CourseId}/enrollments", new EnrollmentRequest(null)));
        await course.TeacherClient.ReadOkAsync<TeacherEnrollmentDto>(
            await course.TeacherClient.PostAsJsonAsync($"/api/v1/teacher/enrollments/{request.Id}/approve", new DecisionRequest(null)));
        return (student, auth.User.Id);
    }

    private static async Task<AttemptDto> StartAsync(HttpClient student, Guid assessmentId) =>
        await student.ReadOkAsync<AttemptDto>(await student.PostAsync($"/api/v1/learning/assessments/{assessmentId}/attempts", null));

    private static async Task AnswerAsync(HttpClient student, Guid attemptId, QuestionDto question, bool correct) =>
        await student.ReadOkAsync<AttemptDto>(await student.PutAsJsonAsync(
            $"/api/v1/learning/attempts/{attemptId}/answers/{question.Id}",
            new AnswerRequest([question.Options.First(option => option.IsCorrect == correct).Id])));

    /// <summary>All Forces right; Energy: the 2-point one wrong, one right, one left unanswered; the unit question right.</summary>
    private static async Task TakeQuizAsync(HttpClient student, Scenario scenario)
    {
        var attempt = await StartAsync(student, scenario.AssessmentId);
        foreach (var question in scenario.Forces)
        {
            await AnswerAsync(student, attempt.Id, question, correct: true);
        }

        await AnswerAsync(student, attempt.Id, scenario.Energy[0], correct: false);
        await AnswerAsync(student, attempt.Id, scenario.Energy[1], correct: true);
        await AnswerAsync(student, attempt.Id, scenario.UnitOnly, correct: true);
        await student.ReadOkAsync<AttemptDto>(await student.PostAsync($"/api/v1/learning/attempts/{attempt.Id}/submit", null));
    }

    [Fact]
    public async Task Student_SeesTheirResultsByTopic_WeakestFirst_WithUnansweredCountedAsWrong()
    {
        var scenario = await PublishedQuizAsync();
        var (student, _) = await ApprovedStudentAsync(scenario.Course);
        var url = $"/api/v1/learning/courses/{scenario.Course.CourseId}/performance";

        var empty = await student.ReadOkAsync<CoursePerformanceDto>(await student.GetAsync(url));
        Assert.Equal((0, null, PerformanceLevel.NotEnoughData), (empty.QuestionCount, empty.Percent, empty.Level));
        Assert.Empty(empty.Groups);

        await TakeQuizAsync(student, scenario);
        var response = await student.GetAsync(url);
        Assert.Contains("no-store", response.Headers.CacheControl!.ToString(), StringComparison.Ordinal);
        var performance = await student.ReadOkAsync<CoursePerformanceDto>(response);

        // 3 + 1 + 1 of 3 + 4 + 1 points.
        Assert.Equal((7, 62.5m, PerformanceLevel.Developing), (performance.QuestionCount, performance.Percent, performance.Level));
        Assert.Collection(
            performance.Groups,
            energy => Assert.Equal(
                (PerformanceGroupKind.Topic, (Guid?)scenario.EnergyId, "Energy", 3, 1, 1m, 4m, 25m, PerformanceLevel.NeedsWork),
                (energy.Kind, energy.Id, energy.Name, energy.QuestionCount, energy.CorrectCount, energy.PointsAwarded, energy.PointsPossible, energy.Percent, energy.Level)),
            forces => Assert.Equal(("Forces", 100m, PerformanceLevel.Strong), (forces.Name, forces.Percent, forces.Level)),
            unit =>
            {
                // No topic: the question counts toward its unit, and one question is too few to judge.
                Assert.Equal((PerformanceGroupKind.Unit, (Guid?)scenario.Course.UnitId, PerformanceLevel.NotEnoughData), (unit.Kind, unit.Id, unit.Level));
                Assert.False(string.IsNullOrEmpty(unit.Name));
            });

        // Deleting a topic leaves its questions untagged (these have no unit or lesson either).
        Assert.Equal(HttpStatusCode.OK, (await scenario.Course.TeacherClient.DeleteAsync($"/api/v1/teacher/topics/{scenario.EnergyId}")).StatusCode);
        var regrouped = await student.ReadOkAsync<CoursePerformanceDto>(await student.GetAsync(url));
        var untagged = regrouped.Groups[0];
        Assert.Equal((PerformanceGroupKind.Untagged, null, null, 25m), (untagged.Kind, untagged.Id, untagged.Name, untagged.Percent));
    }

    [Fact]
    public async Task Teacher_SeesTheClassByTopic_AndEachStudent_OnlyInTheirOwnCourse()
    {
        var scenario = await PublishedQuizAsync();
        var teacher = scenario.Course.TeacherClient;
        var (lina, linaId) = await ApprovedStudentAsync(scenario.Course);
        var (omar, omarId) = await ApprovedStudentAsync(scenario.Course);
        await TakeQuizAsync(lina, scenario);
        await StartAsync(omar, scenario.AssessmentId); // in progress: doesn't count yet

        var view = await teacher.ReadOkAsync<ClassPerformanceDto>(await teacher.GetAsync($"/api/v1/teacher/courses/{scenario.Course.CourseId}/performance"));
        Assert.Equal((2, 1, 7, 62.5m), (view.StudentCount, view.StudentsWithResults, view.QuestionCount, view.Percent));
        var energy = view.Groups[0];
        Assert.Equal(("Energy", 25m, PerformanceLevel.NeedsWork, 1, 1), (energy.Name, energy.Percent, energy.Level, energy.StudentCount, energy.StudentsNeedingWork));
        Assert.Equal(0, view.Groups.Single(group => group.Name == "Forces").StudentsNeedingWork);

        // Students with results come first, with their weakest topic; Omar has none yet.
        Assert.Equal([linaId, omarId], view.Students.Select(student => student.StudentId));
        Assert.Equal(("Energy", 62.5m), (view.Students[0].Weakest!.Name, view.Students[0].Percent));
        Assert.Equal((0, null, null), (view.Students[1].QuestionCount, view.Students[1].Percent, view.Students[1].Weakest));

        var detail = await teacher.ReadOkAsync<StudentCoursePerformanceDto>(
            await teacher.GetAsync($"/api/v1/teacher/courses/{scenario.Course.CourseId}/performance/students/{linaId}"));
        Assert.Equal((linaId, view.Students[0].Name, 3), (detail.StudentId, detail.StudentName, detail.Performance.Groups.Count));

        // Another teacher's course, a student outside the course, and students on teacher routes are refused.
        var other = factory.Authorized((await factory.VerifiedTeacherAsync()).AccessToken);
        Assert.Equal(HttpStatusCode.NotFound, (await other.GetAsync($"/api/v1/teacher/courses/{scenario.Course.CourseId}/performance")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound,
            (await other.GetAsync($"/api/v1/teacher/courses/{scenario.Course.CourseId}/performance/students/{linaId}")).StatusCode);
        await CourseScenario.AssertErrorAsync(
            await teacher.GetAsync($"/api/v1/teacher/courses/{scenario.Course.CourseId}/performance/students/{Guid.NewGuid()}"),
            HttpStatusCode.NotFound,
            "enrollment.not_found");
        Assert.Equal(HttpStatusCode.Forbidden, (await lina.GetAsync($"/api/v1/teacher/courses/{scenario.Course.CourseId}/performance")).StatusCode);

        var stranger = factory.Authorized((await factory.CreateClient().RegisterStudentAsync()).AccessToken);
        await CourseScenario.AssertErrorAsync(
            await stranger.GetAsync($"/api/v1/learning/courses/{scenario.Course.CourseId}/performance"), HttpStatusCode.NotFound, "course.not_found");
    }
}
