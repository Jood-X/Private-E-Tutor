using System.Security.Cryptography;
using ETutor.Application.Abstractions;
using ETutor.Application.Common;
using ETutor.Application.Common.Results;
using ETutor.Application.Common.Validation;
using ETutor.Application.Learning;
using ETutor.Application.Progress;
using ETutor.Domain.Assessments;
using ETutor.Domain.Content;
using ETutor.Domain.Enrollments;
using ETutor.Domain.Files;
using FluentValidation;
using Microsoft.EntityFrameworkCore;

namespace ETutor.Application.Assessments;

/// <summary>
/// Students working on assignments: text and files are saved as a draft, then handed in. Changing handed-in work turns
/// it back into a draft until it is handed in again; graded work can't change. Work after the due date is accepted and
/// marked late (D30). Files are checked by their bytes (PDF, PNG, JPEG) and size, never by name or client content type.
/// </summary>
public sealed class StudentAssignmentService(
    IAppDbContext db,
    ICurrentUser currentUser,
    IClock clock,
    IFileStorage storage,
    Files.FileSafetyCheck safety,
    IDatabaseErrors databaseErrors,
    ActivityRecorder activity,
    IValidator<SubmissionTextRequest> textValidator)
{
    public async Task<Result<IReadOnlyList<StudentAssignmentSummaryDto>>> ListForCourseAsync(Guid courseId, CancellationToken cancellationToken)
    {
        var studentId = currentUser.RequireUserId();
        if (!await db.Enrollments.AnyAsync(
                e => e.CourseId == courseId && e.StudentId == studentId && e.Status == EnrollmentStatus.Approved, cancellationToken))
        {
            return Error.NotFound(ErrorCodes.Course.NotFound, "Course not found.");
        }

        var rows = await Visible().AsNoTracking()
            .Where(assignment => assignment.CourseId == courseId)
            .OrderBy(assignment => assignment.DueAtUtc == null)
            .ThenBy(assignment => assignment.DueAtUtc)
            .ThenBy(assignment => assignment.CreatedAtUtc)
            .Select(assignment => new
            {
                assignment.Id,
                assignment.Title,
                assignment.LessonId,
                assignment.AvailableFromUtc,
                assignment.DueAtUtc,
                assignment.MaxPoints,
                assignment.Status,
                Mine = db.AssignmentSubmissions
                    .Where(item => item.AssessmentId == assignment.Id && item.StudentId == studentId)
                    .Select(item => new { item.Status, item.IsLate, item.Grade })
                    .FirstOrDefault(),
            })
            .ToListAsync(cancellationToken);

        var now = clock.UtcNow;
        return rows.ConvertAll(row => new StudentAssignmentSummaryDto(
            row.Id,
            row.Title,
            row.LessonId,
            row.AvailableFromUtc,
            row.DueAtUtc,
            row.MaxPoints,
            AssignmentRules.AcceptsWork(row.Status, now, row.AvailableFromUtc),
            row.Mine?.Status,
            row.Mine?.IsLate ?? false,
            row.Mine?.Status == SubmissionStatus.Graded ? row.Mine.Grade : null));
    }

    public async Task<Result<StudentAssignmentDto>> GetAsync(Guid assignmentId, CancellationToken cancellationToken)
    {
        var assignment = await Visible().AsNoTracking().FirstOrDefaultAsync(item => item.Id == assignmentId, cancellationToken);
        if (assignment is null)
        {
            return NotFound();
        }

        var studentId = currentUser.RequireUserId();
        var submission = await SubmissionQueries.Project(db, db.AssignmentSubmissions
                .Where(item => item.AssessmentId == assignmentId && item.StudentId == studentId))
            .FirstOrDefaultAsync(cancellationToken);
        return new StudentAssignmentDto(
            assignment.Id,
            assignment.Title,
            assignment.Instructions,
            assignment.LessonId,
            assignment.AvailableFromUtc,
            assignment.DueAtUtc,
            assignment.MaxPoints,
            AssignmentRules.AcceptsWork(assignment.Status, clock.UtcNow, assignment.AvailableFromUtc),
            submission);
    }

    /// <summary>Saves the text (creating the draft on first use).</summary>
    public async Task<Result<StudentAssignmentDto>> SaveTextAsync(Guid assignmentId, SubmissionTextRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (await textValidator.ValidateToErrorsAsync(request, cancellationToken) is { } invalid)
        {
            return Result<StudentAssignmentDto>.Failure(invalid);
        }

        var editable = await EditableAsync(assignmentId, cancellationToken);
        if (!editable.IsSuccess)
        {
            return Result<StudentAssignmentDto>.Failure(editable.Errors);
        }

        var submission = editable.Value;
        submission.BodyText = string.IsNullOrWhiteSpace(request.BodyText) ? null : request.BodyText;
        Touch(submission);
        await SaveAsync(cancellationToken);
        return await GetAsync(assignmentId, cancellationToken);
    }

    public async Task<Result<StudentAssignmentDto>> AddFileAsync(Guid assignmentId, SubmissionUpload upload, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(upload);
        if (upload.Length is <= 0 or > AssignmentRules.MaxFileBytes)
        {
            return Error.Validation(ErrorCodes.Assignment.FileTooLarge, "Files must be between 1 byte and 10 MB.", "file");
        }

        var editable = await EditableAsync(assignmentId, cancellationToken);
        if (!editable.IsSuccess)
        {
            return Result<StudentAssignmentDto>.Failure(editable.Errors);
        }

        var submission = editable.Value;
        if (submission.Files.Count >= AssignmentRules.MaxFiles)
        {
            return Error.BusinessRule(ErrorCodes.Assignment.TooManyFiles, $"At most {AssignmentRules.MaxFiles} files.");
        }

        // Buffer (bounded by the size limit) so the type check and hash come from the exact bytes stored.
        using var buffer = new MemoryStream();
        await upload.Content.CopyToAsync(buffer, cancellationToken);
        var bytes = buffer.ToArray();
        if (bytes.Length > AssignmentRules.MaxFileBytes)
        {
            return Error.Validation(ErrorCodes.Assignment.FileTooLarge, "Files must be between 1 byte and 10 MB.", "file");
        }

        if (AssignmentRules.DetectFileType(bytes) is not { } type)
        {
            return Error.Validation(ErrorCodes.Assignment.InvalidFile, "Only PDF, PNG and JPEG files are supported.", "file");
        }

        if (await safety.CheckAsync(bytes, submission.StudentId, FilePurpose.SubmissionFile, cancellationToken) is { } unsafeFile)
        {
            return unsafeFile;
        }

        var key = await storage.SaveAsync(new MemoryStream(bytes, writable: false), type.Extension, cancellationToken);
        try
        {
            var file = new StoredFile
            {
                Id = Guid.NewGuid(),
                OwnerUserId = submission.StudentId,
                Purpose = FilePurpose.SubmissionFile,
                StorageProvider = storage.ProviderName,
                StorageKey = key,
                OriginalFileName = SafeFileName(upload.FileName, type.Extension),
                ContentType = type.ContentType,
                SizeBytes = bytes.Length,
                Sha256 = SHA256.HashData(bytes),
                CreatedAtUtc = clock.UtcNow,
            };
            db.StoredFiles.Add(file);
            submission.Files.Add(new SubmissionFile { SubmissionId = submission.Id, FileId = file.Id });
            Touch(submission);
            await SaveAsync(cancellationToken); // one transaction: file row, link and submission
        }
        catch
        {
            // Don't leave orphaned bytes when the database write fails.
            await storage.DeleteAsync(key, CancellationToken.None);
            throw;
        }

        return await GetAsync(assignmentId, cancellationToken);
    }

    public async Task<Result<StudentAssignmentDto>> RemoveFileAsync(Guid assignmentId, Guid fileId, CancellationToken cancellationToken)
    {
        var editable = await EditableAsync(assignmentId, cancellationToken);
        if (!editable.IsSuccess)
        {
            return Result<StudentAssignmentDto>.Failure(editable.Errors);
        }

        // (A draft created by EditableAsync has no files, so it is never saved here.)
        var mine = editable.Value;
        var link = mine.Files.FirstOrDefault(item => item.FileId == fileId);
        if (link is null)
        {
            return Error.NotFound(ErrorCodes.Assignment.FileNotFound, "File not found.");
        }

        var key = link.File!.StorageKey;
        mine.Files.Remove(link);
        db.StoredFiles.Remove(link.File);
        Touch(mine);
        await db.SaveChangesAsync(cancellationToken);
        // Bytes go after the rows; a failure here leaves an unreferenced blob, never a row without bytes.
        await storage.DeleteAsync(key, CancellationToken.None);
        return await GetAsync(assignmentId, cancellationToken);
    }

    /// <summary>Hands the work in (again). Late when after the due date.</summary>
    public Task<Result<StudentAssignmentDto>> SubmitAsync(Guid assignmentId, CancellationToken cancellationToken) =>
        db.ExecuteInTransactionAsync<StudentAssignmentDto>(async ct =>
        {
            var assignment = await Visible().AsNoTracking().FirstOrDefaultAsync(item => item.Id == assignmentId, ct);
            if (assignment is null)
            {
                return NotFound();
            }

            var mine = await MineAsync(assignmentId, ct);
            if (mine is null || !AssignmentRules.HasContent(mine.BodyText, mine.Files.Count))
            {
                return Error.BusinessRule(ErrorCodes.Assignment.EmptySubmission, "Add some text or a file before handing in.");
            }

            if (!AssignmentRules.CanEdit(mine.Status))
            {
                return AlreadyGraded();
            }

            var now = clock.UtcNow;
            if (!AssignmentRules.AcceptsWork(assignment.Status, now, assignment.AvailableFromUtc))
            {
                return NotOpen();
            }

            if (mine.Status == SubmissionStatus.Submitted)
            {
                return await GetAsync(assignmentId, ct); // already handed in, nothing changed since
            }

            mine.Status = SubmissionStatus.Submitted;
            mine.SubmittedAtUtc = now;
            mine.IsLate = AssignmentRules.IsLate(now, assignment.DueAtUtc);
            mine.UpdatedAtUtc = now;
            await activity.RecordAsync(mine.EnrollmentId, ct);
            await db.SaveChangesAsync(ct);
            return await GetAsync(assignmentId, ct);
        }, cancellationToken);

    public async Task<Result<FileDownload>> OpenFileAsync(Guid assignmentId, Guid fileId, CancellationToken cancellationToken)
    {
        var studentId = currentUser.RequireUserId();
        var visible = Visible();
        var file = await db.SubmissionFiles.AsNoTracking()
            .Where(item => item.FileId == fileId)
            .Where(item => db.AssignmentSubmissions.Any(submission => submission.Id == item.SubmissionId
                && submission.AssessmentId == assignmentId && submission.StudentId == studentId
                && visible.Any(assignment => assignment.Id == assignmentId)))
            .Select(item => new { item.File!.StorageKey, item.File.ContentType, item.File.OriginalFileName })
            .FirstOrDefaultAsync(cancellationToken);
        if (file is null)
        {
            return Error.NotFound(ErrorCodes.Assignment.FileNotFound, "File not found.");
        }

        return new FileDownload(await storage.OpenReadAsync(file.StorageKey, cancellationToken), file.ContentType, file.OriginalFileName);
    }

    /// <summary>The student's submission, created as a draft on first use, if they may still change it.</summary>
    private async Task<Result<AssignmentSubmission>> EditableAsync(Guid assignmentId, CancellationToken cancellationToken)
    {
        var assignment = await Visible().AsNoTracking().FirstOrDefaultAsync(item => item.Id == assignmentId, cancellationToken);
        if (assignment is null)
        {
            return NotFound();
        }

        if (!AssignmentRules.AcceptsWork(assignment.Status, clock.UtcNow, assignment.AvailableFromUtc))
        {
            return NotOpen();
        }

        var mine = await MineAsync(assignmentId, cancellationToken);
        if (mine is not null)
        {
            return AssignmentRules.CanEdit(mine.Status) ? mine : AlreadyGraded();
        }

        var studentId = currentUser.RequireUserId();
        var enrollmentId = await db.Enrollments
            .Where(e => e.CourseId == assignment.CourseId && e.StudentId == studentId && e.Status == EnrollmentStatus.Approved)
            .Select(e => e.Id)
            .FirstAsync(cancellationToken);
        var now = clock.UtcNow;
        mine = new AssignmentSubmission
        {
            Id = Guid.NewGuid(),
            AssessmentId = assignmentId,
            EnrollmentId = enrollmentId,
            StudentId = studentId,
            CreatedAtUtc = now,
            UpdatedAtUtc = now,
        };
        db.AssignmentSubmissions.Add(mine);
        return mine;
    }

    private async Task SaveAsync(CancellationToken cancellationToken)
    {
        try
        {
            await db.SaveChangesAsync(cancellationToken);
        }
        catch (DbUpdateException exception) when (databaseErrors.IsUniqueViolation(exception))
        {
            // Two first saves raced and both created the draft; the unique index kept one. The client retries.
            throw new DbUpdateConcurrencyException("The submission was created by a parallel request.", exception);
        }
    }

    /// <summary>Any change to handed-in work makes it a draft again until it is handed in again.</summary>
    private void Touch(AssignmentSubmission submission)
    {
        submission.Status = SubmissionStatus.Draft;
        submission.UpdatedAtUtc = clock.UtcNow;
    }

    private Task<AssignmentSubmission?> MineAsync(Guid assignmentId, CancellationToken cancellationToken)
    {
        var studentId = currentUser.RequireUserId();
        var visible = Visible();
        return db.AssignmentSubmissions
            .Include(item => item.Files).ThenInclude(item => item.File)
            .Where(item => item.AssessmentId == assignmentId && item.StudentId == studentId && visible.Any(assignment => assignment.Id == assignmentId))
            .FirstOrDefaultAsync(cancellationToken);
    }

    /// <summary>
    /// Assignments of courses the student is approved in: published ones, and archived ones they worked on (read-only).
    /// </summary>
    private IQueryable<Assessment> Visible()
    {
        var studentId = currentUser.RequireUserId();
        return db.Assessments.Where(assessment =>
            assessment.Kind == AssessmentKind.Assignment
            && (assessment.Status == ContentStatus.Published
                || (assessment.Status == ContentStatus.Archived
                    && db.AssignmentSubmissions.Any(item => item.AssessmentId == assessment.Id && item.StudentId == studentId)))
            && db.Enrollments.Any(e => e.CourseId == assessment.CourseId && e.StudentId == studentId && e.Status == EnrollmentStatus.Approved));
    }

    private static string SafeFileName(string fileName, string extension)
    {
        var name = Path.GetFileName(fileName ?? string.Empty).Trim();
        if (string.IsNullOrEmpty(name))
        {
            name = "file" + extension;
        }

        return name.Length <= 255 ? name : name[^255..];
    }

    private static Error NotFound() => Error.NotFound(ErrorCodes.Assessment.NotFound, "Assignment not found.");

    private static Error NotOpen() => Error.BusinessRule(ErrorCodes.Assessment.NotOpen, "This assignment isn't open.");

    private static Error AlreadyGraded() => Error.BusinessRule(ErrorCodes.Assignment.AlreadyGraded, "Graded work can't be changed.");
}
