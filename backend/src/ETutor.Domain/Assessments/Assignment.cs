using ETutor.Domain.Content;
using ETutor.Domain.Files;

namespace ETutor.Domain.Assessments;

public enum SubmissionStatus : byte
{
    /// <summary>Saved by the student, not yet handed in. The teacher doesn't see it.</summary>
    Draft = 1,
    Submitted = 2,
    Graded = 3,
}

/// <summary>
/// A student's work on an assignment (an <see cref="Assessment"/> of kind <see cref="AssessmentKind.Assignment"/>):
/// free text plus files, graded by the teacher. One per student and assignment.
/// </summary>
public sealed class AssignmentSubmission
{
    public Guid Id { get; set; }

    public Guid AssessmentId { get; set; }

    public Guid EnrollmentId { get; set; }

    public Guid StudentId { get; set; }

    public SubmissionStatus Status { get; set; } = SubmissionStatus.Draft;

    public string? BodyText { get; set; }

    /// <summary>When it was last handed in; null while a draft.</summary>
    public DateTime? SubmittedAtUtc { get; set; }

    /// <summary>Handed in after the due date.</summary>
    public bool IsLate { get; set; }

    public decimal? Grade { get; set; }

    public string? Feedback { get; set; }

    public DateTime? GradedAtUtc { get; set; }

    public byte[] RowVersion { get; set; } = [];

    public DateTime CreatedAtUtc { get; set; }

    public DateTime UpdatedAtUtc { get; set; }

    public Assessment? Assessment { get; set; }

    public List<SubmissionFile> Files { get; set; } = [];
}

public sealed class SubmissionFile
{
    public Guid SubmissionId { get; set; }

    public Guid FileId { get; set; }

    public StoredFile? File { get; set; }
}

/// <summary>Pure assignment rules (D30). Unit-tested.</summary>
public static class AssignmentRules
{
    public const int MaxFiles = 5;
    public const long MaxFileBytes = 10 * 1024 * 1024;
    public const int BodyMax = 20_000;
    public const int FeedbackMax = 4000;
    public const decimal MaxPoints = 1000m;

    private static readonly byte[] Pdf = "%PDF-"u8.ToArray();
    private static readonly byte[] Png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    private static readonly byte[] Jpeg = [0xFF, 0xD8, 0xFF];

    /// <summary>The file's type from its first bytes (never from its name): PDF, PNG or JPEG; otherwise null.</summary>
    public static (string ContentType, string Extension)? DetectFileType(ReadOnlySpan<byte> bytes) =>
        bytes.StartsWith(Pdf) ? ("application/pdf", ".pdf")
        : bytes.StartsWith(Png) ? ("image/png", ".png")
        : bytes.StartsWith(Jpeg) ? ("image/jpeg", ".jpg")
        : null;

    /// <summary>Students can work on it once it is published and available; after the due date work is accepted as late.</summary>
    public static bool AcceptsWork(ContentStatus status, DateTime nowUtc, DateTime? availableFromUtc) =>
        status == ContentStatus.Published && (availableFromUtc is null || nowUtc >= availableFromUtc);

    /// <summary>The student can change their work (and hand it in again) until the teacher grades it.</summary>
    public static bool CanEdit(SubmissionStatus status) => status != SubmissionStatus.Graded;

    public static bool IsLate(DateTime submittedAtUtc, DateTime? dueAtUtc) =>
        dueAtUtc is { } due && submittedAtUtc > due + AssessmentRules.Grace;

    /// <summary>Handing in needs some text or at least one file.</summary>
    public static bool HasContent(string? bodyText, int fileCount) => !string.IsNullOrWhiteSpace(bodyText) || fileCount > 0;

    public static bool IsValidGrade(decimal grade, decimal maxPoints) => grade >= 0 && grade <= maxPoints;

    public enum StatusProblem
    {
        HasSubmissions,
        NotAllowed,
    }

    /// <summary>
    /// Same lifecycle as quizzes: publish from draft or archived, archive when published, back to draft only while no
    /// student has started work.
    /// </summary>
    public static StatusProblem? CheckStatusChange(ContentStatus from, ContentStatus to, bool hasSubmissions) =>
        (from, to) switch
        {
            _ when from == to => null,
            (ContentStatus.Draft or ContentStatus.Archived, ContentStatus.Published) => null,
            (ContentStatus.Published, ContentStatus.Archived) => null,
            (_, ContentStatus.Draft) when hasSubmissions => StatusProblem.HasSubmissions,
            (ContentStatus.Published or ContentStatus.Archived, ContentStatus.Draft) => null,
            _ => StatusProblem.NotAllowed,
        };
}
