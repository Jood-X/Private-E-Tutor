using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using ETutor.Application.Common.Validation;
using ETutor.Application.Learning;
using ETutor.Domain.Assessments;
using ETutor.Domain.Content;
using FluentValidation;
using Microsoft.EntityFrameworkCore;

namespace ETutor.Application.Assessments;

/// <summary>
/// Assignments in the teacher's own courses: settings, status, and grading the work students hand in. Drafts that
/// students are still working on are never shown to the teacher.
/// </summary>
public sealed class TeacherAssignmentService(
    IAppDbContext db,
    ICurrentUser currentUser,
    IClock clock,
    IFileStorage storage,
    IValidator<AssignmentRequest> validator,
    IValidator<GradeRequest> gradeValidator)
{
    public async Task<Result<IReadOnlyList<TeacherAssignmentSummaryDto>>> ListAsync(Guid courseId, CancellationToken cancellationToken)
    {
        if (!await OwnsCourseAsync(courseId, cancellationToken))
        {
            return Error.NotFound(ErrorCodes.Course.NotFound, "Course not found.");
        }

        return await Owned().AsNoTracking()
            .Where(assignment => assignment.CourseId == courseId)
            .OrderBy(assignment => assignment.DueAtUtc == null)
            .ThenBy(assignment => assignment.DueAtUtc)
            .ThenBy(assignment => assignment.CreatedAtUtc)
            .Select(assignment => new TeacherAssignmentSummaryDto(
                assignment.Id,
                assignment.Title,
                assignment.Status,
                assignment.MaxPoints,
                assignment.DueAtUtc,
                db.AssignmentSubmissions.Count(item => item.AssessmentId == assignment.Id && item.Status != SubmissionStatus.Draft),
                db.AssignmentSubmissions.Count(item => item.AssessmentId == assignment.Id && item.Status == SubmissionStatus.Graded)))
            .ToListAsync(cancellationToken);
    }

    public async Task<Result<TeacherAssignmentDto>> GetAsync(Guid assignmentId, CancellationToken cancellationToken)
    {
        var dto = await Owned().AsNoTracking()
            .Where(item => item.Id == assignmentId)
            .Select(item => new TeacherAssignmentDto(
                item.Id,
                item.CourseId,
                item.Title,
                item.Instructions,
                item.Status,
                item.UnitId,
                item.LessonId,
                item.AvailableFromUtc,
                item.DueAtUtc,
                item.MaxPoints,
                db.AssignmentSubmissions.Any(submission => submission.AssessmentId == item.Id),
                db.AssignmentSubmissions.Count(submission => submission.AssessmentId == item.Id && submission.Status != SubmissionStatus.Draft),
                db.AssignmentSubmissions.Count(submission => submission.AssessmentId == item.Id && submission.Status == SubmissionStatus.Graded)))
            .FirstOrDefaultAsync(cancellationToken);
        return dto is null ? NotFound() : dto;
    }

    public async Task<Result<TeacherAssignmentDto>> CreateAsync(Guid courseId, AssignmentRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (await ValidateAsync(courseId, request, cancellationToken) is { } problem)
        {
            return Result<TeacherAssignmentDto>.Failure(problem);
        }

        if (!await OwnsCourseAsync(courseId, cancellationToken))
        {
            return Error.NotFound(ErrorCodes.Course.NotFound, "Course not found.");
        }

        var assignment = new Assessment { Id = Guid.NewGuid(), CourseId = courseId, Kind = AssessmentKind.Assignment, Title = string.Empty };
        Apply(assignment, request);
        db.Assessments.Add(assignment);
        await db.SaveChangesAsync(cancellationToken);
        return await GetAsync(assignment.Id, cancellationToken);
    }

    /// <summary>Changes the settings. Maximum points can't drop below a grade already given.</summary>
    public async Task<Result<TeacherAssignmentDto>> UpdateAsync(Guid assignmentId, AssignmentRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        var assignment = await Owned().FirstOrDefaultAsync(item => item.Id == assignmentId, cancellationToken);
        if (assignment is null)
        {
            return NotFound();
        }

        if (await ValidateAsync(assignment.CourseId, request, cancellationToken) is { } problem)
        {
            return Result<TeacherAssignmentDto>.Failure(problem);
        }

        if (await db.AssignmentSubmissions.AnyAsync(item => item.AssessmentId == assignmentId && item.Grade > request.MaxPoints, cancellationToken))
        {
            return Error.Validation(ErrorCodes.Assignment.InvalidGrade, "Some grades are higher than these maximum points.", "maxPoints");
        }

        Apply(assignment, request);
        await db.SaveChangesAsync(cancellationToken);
        return await GetAsync(assignmentId, cancellationToken);
    }

    public async Task<Result<TeacherAssignmentDto>> ChangeStatusAsync(Guid assignmentId, ContentStatus status, CancellationToken cancellationToken)
    {
        var assignment = await Owned().FirstOrDefaultAsync(item => item.Id == assignmentId, cancellationToken);
        if (assignment is null)
        {
            return NotFound();
        }

        var hasSubmissions = await db.AssignmentSubmissions.AnyAsync(item => item.AssessmentId == assignmentId, cancellationToken);
        switch (AssignmentRules.CheckStatusChange(assignment.Status, status, hasSubmissions))
        {
            case AssignmentRules.StatusProblem.HasSubmissions:
                return Error.BusinessRule(ErrorCodes.Assignment.HasSubmissions, "Students have started work; archive it instead.");
            case AssignmentRules.StatusProblem.NotAllowed:
                return Error.BusinessRule(ErrorCodes.Assessment.StatusChangeNotAllowed, "That status change isn't allowed.");
        }

        assignment.Status = status;
        await db.SaveChangesAsync(cancellationToken);
        return await GetAsync(assignmentId, cancellationToken);
    }

    /// <summary>Deletes a draft that no student has worked on.</summary>
    public async Task<Result<bool>> DeleteAsync(Guid assignmentId, CancellationToken cancellationToken)
    {
        var assignment = await Owned().FirstOrDefaultAsync(item => item.Id == assignmentId, cancellationToken);
        if (assignment is null)
        {
            return NotFound();
        }

        if (assignment.Status != ContentStatus.Draft
            || await db.AssignmentSubmissions.AnyAsync(item => item.AssessmentId == assignmentId, cancellationToken))
        {
            return Error.BusinessRule(ErrorCodes.Course.OnlyDraftCanBeDeleted, "Only drafts without submissions can be deleted.");
        }

        db.Assessments.Remove(assignment);
        await db.SaveChangesAsync(cancellationToken);
        return true;
    }

    /// <summary>Handed-in work, ungraded first, then by the time it was handed in.</summary>
    public async Task<Result<IReadOnlyList<SubmissionSummaryDto>>> SubmissionsAsync(Guid assignmentId, CancellationToken cancellationToken)
    {
        if (!await Owned().AnyAsync(item => item.Id == assignmentId, cancellationToken))
        {
            return NotFound();
        }

        return await db.AssignmentSubmissions.AsNoTracking()
            .Where(item => item.AssessmentId == assignmentId && item.Status != SubmissionStatus.Draft)
            .OrderBy(item => item.Status == SubmissionStatus.Graded)
            .ThenBy(item => item.SubmittedAtUtc)
            .Select(item => new SubmissionSummaryDto(
                item.Id,
                item.StudentId,
                db.UserProfiles.Where(user => user.Id == item.StudentId).Select(user => user.DisplayName).First(),
                item.Status,
                item.SubmittedAtUtc,
                item.IsLate,
                item.Grade,
                item.Files.Count))
            .ToListAsync(cancellationToken);
    }

    public async Task<Result<SubmissionDto>> GetSubmissionAsync(Guid submissionId, CancellationToken cancellationToken)
    {
        var dto = await SubmissionQueries.Project(db, Reviewable().Where(item => item.Id == submissionId)).FirstOrDefaultAsync(cancellationToken);
        return dto is null ? SubmissionNotFound() : dto;
    }

    /// <summary>Grades (or re-grades) handed-in work. Once graded the student can no longer change it.</summary>
    public async Task<Result<SubmissionDto>> GradeAsync(Guid submissionId, GradeRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (await gradeValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<SubmissionDto>.Failure(invalid);
        }

        var submission = await Reviewable().Include(item => item.Assessment).FirstOrDefaultAsync(item => item.Id == submissionId, cancellationToken);
        if (submission is null)
        {
            return SubmissionNotFound();
        }

        if (!AssignmentRules.IsValidGrade(request.Grade, submission.Assessment!.MaxPoints))
        {
            return Error.Validation(ErrorCodes.Assignment.InvalidGrade, "The grade must be between 0 and the maximum points.", "grade");
        }

        submission.Grade = request.Grade;
        submission.Feedback = string.IsNullOrWhiteSpace(request.Feedback) ? null : request.Feedback.Trim();
        submission.Status = SubmissionStatus.Graded;
        submission.GradedAtUtc = clock.UtcNow;
        await db.SaveChangesAsync(cancellationToken);
        return await GetSubmissionAsync(submissionId, cancellationToken);
    }

    public async Task<Result<FileDownload>> OpenFileAsync(Guid submissionId, Guid fileId, CancellationToken cancellationToken)
    {
        var file = await Reviewable().Where(item => item.Id == submissionId)
            .SelectMany(item => item.Files)
            .Where(item => item.FileId == fileId)
            .Select(item => new { item.File!.StorageKey, item.File.ContentType, item.File.OriginalFileName })
            .FirstOrDefaultAsync(cancellationToken);
        if (file is null)
        {
            return Error.NotFound(ErrorCodes.Assignment.FileNotFound, "File not found.");
        }

        return new FileDownload(await storage.OpenReadAsync(file.StorageKey, cancellationToken), file.ContentType, file.OriginalFileName);
    }

    private async Task<IReadOnlyList<Error>?> ValidateAsync(Guid courseId, AssignmentRequest request, CancellationToken cancellationToken)
    {
        if (await validator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return invalid;
        }

        var placementOk =
            (request.UnitId is not { } unitId || await db.Units.AnyAsync(unit => unit.Id == unitId && unit.CourseId == courseId, cancellationToken))
            && (request.LessonId is not { } lessonId || await db.Lessons.AnyAsync(
                lesson => lesson.Id == lessonId && lesson.CourseId == courseId && (request.UnitId == null || lesson.UnitId == request.UnitId),
                cancellationToken));
        return placementOk
            ? null
            : [Error.Validation(ErrorCodes.Assessment.InvalidPlacement, "The unit and lesson must belong to this course.", "lessonId")];
    }

    private static void Apply(Assessment assignment, AssignmentRequest request)
    {
        assignment.Title = request.Title.Trim();
        assignment.Instructions = request.Instructions.Trim();
        assignment.UnitId = request.UnitId;
        assignment.LessonId = request.LessonId;
        assignment.AvailableFromUtc = request.AvailableFromUtc;
        assignment.DueAtUtc = request.DueAtUtc;
        assignment.MaxPoints = request.MaxPoints;
    }

    private IQueryable<Assessment> Owned()
    {
        var teacherId = currentUser.RequireUserId();
        return db.Assessments.Where(assessment => assessment.Kind == AssessmentKind.Assignment
            && db.Courses.Any(course => course.Id == assessment.CourseId && course.TeacherId == teacherId));
    }

    /// <summary>Handed-in work on the teacher's own assignments.</summary>
    private IQueryable<Domain.Assessments.AssignmentSubmission> Reviewable()
    {
        var owned = Owned();
        return db.AssignmentSubmissions.Where(item => item.Status != SubmissionStatus.Draft && owned.Any(assignment => assignment.Id == item.AssessmentId));
    }

    private Task<bool> OwnsCourseAsync(Guid courseId, CancellationToken cancellationToken)
    {
        var teacherId = currentUser.RequireUserId();
        return db.Courses.AnyAsync(course => course.Id == courseId && course.TeacherId == teacherId, cancellationToken);
    }

    private static Error NotFound() => Error.NotFound(ErrorCodes.Assessment.NotFound, "Assignment not found.");

    private static Error SubmissionNotFound() => Error.NotFound(ErrorCodes.Assignment.SubmissionNotFound, "Submission not found.");
}

/// <summary>Projection shared by the teacher's and the student's view of a submission.</summary>
internal static class SubmissionQueries
{
    public static IQueryable<SubmissionDto> Project(IAppDbContext db, IQueryable<Domain.Assessments.AssignmentSubmission> submissions) =>
        submissions.Select(item => new SubmissionDto(
            item.Id,
            item.AssessmentId,
            item.Assessment!.Title,
            item.Assessment.MaxPoints,
            db.UserProfiles.Where(user => user.Id == item.StudentId).Select(user => user.DisplayName).First(),
            item.Status,
            item.BodyText,
            item.SubmittedAtUtc,
            item.IsLate,
            item.Grade,
            item.Feedback,
            item.GradedAtUtc,
            item.Files.OrderBy(file => file.File!.CreatedAtUtc)
                .Select(file => new SubmissionFileDto(file.FileId, file.File!.OriginalFileName, file.File.ContentType, file.File.SizeBytes))
                .ToList()));
}
