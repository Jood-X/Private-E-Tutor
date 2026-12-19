using ETutor.Api.Common;
using ETutor.Api.Security;
using ETutor.Application.Assessments;
using ETutor.Application.Common;
using ETutor.Application.Courses;
using ETutor.Domain.Assessments;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace ETutor.Api.Controllers;

/// <summary>Topics, the question bank, and quizzes/mock exams in the teacher's own courses (other teachers' → 404).</summary>
[Authorize(Policy = Policies.Teacher)]
[Route(ApiRoutes.V1 + "/teacher")]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status401Unauthorized)]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status403Forbidden)]
[ProducesResponseType<ApiResponse<object>>(StatusCodes.Status404NotFound)]
public sealed class TeacherAssessmentsController(QuestionBankService bank, TeacherAssessmentService assessments) : ApiControllerBase
{
    // ---- Topics

    [HttpGet("courses/{courseId:guid}/topics")]
    [ProducesResponseType<ApiResponse<IReadOnlyList<TopicDto>>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<TopicDto>>>> Topics(Guid courseId, CancellationToken cancellationToken) =>
        FromResult(await bank.ListTopicsAsync(courseId, cancellationToken));

    [HttpPost("courses/{courseId:guid}/topics")]
    [ProducesResponseType<ApiResponse<TopicDto>>(StatusCodes.Status201Created)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status409Conflict)]
    public async Task<ActionResult<ApiResponse<TopicDto>>> CreateTopic(Guid courseId, TopicRequest request, CancellationToken cancellationToken) =>
        FromResult(await bank.CreateTopicAsync(courseId, request, cancellationToken), StatusCodes.Status201Created);

    [HttpPut("topics/{topicId:guid}")]
    [ProducesResponseType<ApiResponse<TopicDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status409Conflict)]
    public async Task<ActionResult<ApiResponse<TopicDto>>> RenameTopic(Guid topicId, TopicRequest request, CancellationToken cancellationToken) =>
        FromResult(await bank.RenameTopicAsync(topicId, request, cancellationToken));

    /// <summary>Deletes a topic; its questions stay without a topic.</summary>
    [HttpDelete("topics/{topicId:guid}")]
    [ProducesResponseType<ApiResponse<bool>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<bool>>> DeleteTopic(Guid topicId, CancellationToken cancellationToken) =>
        FromResult(await bank.DeleteTopicAsync(topicId, cancellationToken));

    // ---- Questions

    [HttpGet("courses/{courseId:guid}/questions")]
    [ProducesResponseType<ApiResponse<PagedResult<QuestionDto>>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<PagedResult<QuestionDto>>>> Questions(
        Guid courseId,
        [FromQuery] Guid? topicId,
        [FromQuery] Guid? lessonId,
        [FromQuery] QuestionStatus? status,
        [FromQuery] string? search,
        [FromQuery] int page = 1,
        [FromQuery] int pageSize = PageRequest.DefaultPageSize,
        CancellationToken cancellationToken = default) =>
        FromResult(await bank.ListQuestionsAsync(
            courseId, new QuestionQuery(topicId, lessonId, status ?? QuestionStatus.Active, search), new PageRequest(page, pageSize), cancellationToken));

    [HttpPost("courses/{courseId:guid}/questions")]
    [ProducesResponseType<ApiResponse<QuestionDto>>(StatusCodes.Status201Created)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    public async Task<ActionResult<ApiResponse<QuestionDto>>> CreateQuestion(Guid courseId, QuestionRequest request, CancellationToken cancellationToken) =>
        FromResult(await bank.CreateQuestionAsync(courseId, request, cancellationToken), StatusCodes.Status201Created);

    [HttpGet("questions/{questionId:guid}")]
    [ProducesResponseType<ApiResponse<QuestionDto>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<QuestionDto>>> Question(Guid questionId, CancellationToken cancellationToken) =>
        FromResult(await bank.GetQuestionAsync(questionId, cancellationToken));

    /// <summary>Edits a question. A locked question (already given in an attempt) gets an edited copy; the original is retired.</summary>
    [HttpPut("questions/{questionId:guid}")]
    [ProducesResponseType<ApiResponse<QuestionDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    public async Task<ActionResult<ApiResponse<QuestionDto>>> UpdateQuestion(Guid questionId, QuestionRequest request, CancellationToken cancellationToken) =>
        FromResult(await bank.UpdateQuestionAsync(questionId, request, cancellationToken));

    /// <summary>Deletes an unused question; a used one is retired instead.</summary>
    [HttpDelete("questions/{questionId:guid}")]
    [ProducesResponseType<ApiResponse<bool>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<bool>>> DeleteQuestion(Guid questionId, CancellationToken cancellationToken) =>
        FromResult(await bank.DeleteQuestionAsync(questionId, cancellationToken));

    // ---- Assessments

    [HttpGet("courses/{courseId:guid}/assessments")]
    [ProducesResponseType<ApiResponse<IReadOnlyList<TeacherAssessmentSummaryDto>>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<TeacherAssessmentSummaryDto>>>> Assessments(Guid courseId, CancellationToken cancellationToken) =>
        FromResult(await assessments.ListAsync(courseId, cancellationToken));

    [HttpPost("courses/{courseId:guid}/assessments")]
    [ProducesResponseType<ApiResponse<TeacherAssessmentDto>>(StatusCodes.Status201Created)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    public async Task<ActionResult<ApiResponse<TeacherAssessmentDto>>> CreateAssessment(
        Guid courseId, AssessmentRequest request, CancellationToken cancellationToken) =>
        FromResult(await assessments.CreateAsync(courseId, request, cancellationToken), StatusCodes.Status201Created);

    [HttpGet("assessments/{assessmentId:guid}")]
    [ProducesResponseType<ApiResponse<TeacherAssessmentDto>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<TeacherAssessmentDto>>> Assessment(Guid assessmentId, CancellationToken cancellationToken) =>
        FromResult(await assessments.GetAsync(assessmentId, cancellationToken));

    [HttpPut("assessments/{assessmentId:guid}")]
    [ProducesResponseType<ApiResponse<TeacherAssessmentDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    public async Task<ActionResult<ApiResponse<TeacherAssessmentDto>>> UpdateAssessment(
        Guid assessmentId, AssessmentRequest request, CancellationToken cancellationToken) =>
        FromResult(await assessments.UpdateAsync(assessmentId, request, cancellationToken));

    /// <summary>Replaces the ordered question list (drafts only).</summary>
    [HttpPut("assessments/{assessmentId:guid}/questions")]
    [ProducesResponseType<ApiResponse<TeacherAssessmentDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status400BadRequest)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status422UnprocessableEntity)]
    public async Task<ActionResult<ApiResponse<TeacherAssessmentDto>>> SetQuestions(
        Guid assessmentId, AssessmentQuestionsRequest request, CancellationToken cancellationToken) =>
        FromResult(await assessments.SetQuestionsAsync(assessmentId, request, cancellationToken));

    [HttpPut("assessments/{assessmentId:guid}/status")]
    [ProducesResponseType<ApiResponse<TeacherAssessmentDto>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status422UnprocessableEntity)]
    public async Task<ActionResult<ApiResponse<TeacherAssessmentDto>>> ChangeStatus(
        Guid assessmentId, ChangeStatusRequest request, CancellationToken cancellationToken) =>
        FromResult(await assessments.ChangeStatusAsync(assessmentId, request.Status, cancellationToken));

    [HttpDelete("assessments/{assessmentId:guid}")]
    [ProducesResponseType<ApiResponse<bool>>(StatusCodes.Status200OK)]
    [ProducesResponseType<ApiResponse<object>>(StatusCodes.Status422UnprocessableEntity)]
    public async Task<ActionResult<ApiResponse<bool>>> DeleteAssessment(Guid assessmentId, CancellationToken cancellationToken) =>
        FromResult(await assessments.DeleteAsync(assessmentId, cancellationToken));

    /// <summary>Students who submitted, with the score that counts and pass/fail.</summary>
    [HttpGet("assessments/{assessmentId:guid}/results")]
    [ProducesResponseType<ApiResponse<IReadOnlyList<AssessmentResultDto>>>(StatusCodes.Status200OK)]
    public async Task<ActionResult<ApiResponse<IReadOnlyList<AssessmentResultDto>>>> Results(Guid assessmentId, CancellationToken cancellationToken) =>
        FromResult(await assessments.ResultsAsync(assessmentId, cancellationToken));
}
