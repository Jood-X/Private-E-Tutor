using ETutor.Domain.Common;
using ETutor.Domain.Content;

namespace ETutor.Domain.Assessments;

public enum QuestionType : byte
{
    SingleChoice = 1,
    MultipleChoice = 2,
    TrueFalse = 3,
}

public enum QuestionStatus : byte
{
    Active = 1,

    /// <summary>Replaced by an edited copy or removed from the bank; kept because attempts reference it.</summary>
    Retired = 2,
}

public enum Difficulty : byte
{
    Easy = 1,
    Medium = 2,
    Hard = 3,
}

public enum AssessmentKind : byte
{
    Quiz = 1,
    Exam = 2,

    /// <summary>Free response and files, graded by the teacher (Phase 5b.2).</summary>
    Assignment = 3,
}

/// <summary>When students may see correct answers and explanations.</summary>
public enum ReviewPolicy : byte
{
    AfterSubmit = 1,
    AfterDueDate = 2,
    Never = 3,
}

/// <summary>Which attempt counts when several are allowed.</summary>
public enum AttemptScoring : byte
{
    Highest = 1,
    Latest = 2,
}

public enum AttemptStatus : byte
{
    InProgress = 1,
    Submitted = 2,

    /// <summary>Submitted by the server because the deadline passed.</summary>
    AutoSubmitted = 3,
}

/// <summary>A teacher-defined tag for questions in one course (for performance by topic).</summary>
public sealed class Topic
{
    public Guid Id { get; set; }

    public Guid CourseId { get; set; }

    public required string Name { get; set; }

    public Course? Course { get; set; }
}

/// <summary>A question in a course's bank. Once used in a submitted attempt it is locked: edits create a copy.</summary>
public sealed class Question : IAuditable
{
    public Guid Id { get; set; }

    public Guid CourseId { get; set; }

    public Guid? UnitId { get; set; }

    public Guid? LessonId { get; set; }

    public Guid? TopicId { get; set; }

    public QuestionType Type { get; set; }

    public required string Stem { get; set; }

    public string? Explanation { get; set; }

    public decimal DefaultPoints { get; set; } = 1m;

    public Difficulty Difficulty { get; set; } = Difficulty.Medium;

    public QuestionStatus Status { get; set; } = QuestionStatus.Active;

    public bool IsLocked { get; set; }

    public DateTime CreatedAtUtc { get; set; }

    public DateTime UpdatedAtUtc { get; set; }

    public Course? Course { get; set; }

    public Topic? Topic { get; set; }

    public List<QuestionOption> Options { get; set; } = [];
}

public sealed class QuestionOption
{
    public Guid Id { get; set; }

    public Guid QuestionId { get; set; }

    public required string Text { get; set; }

    public bool IsCorrect { get; set; }

    public int SortOrder { get; set; }
}

/// <summary>A quiz, mock exam or assignment in a course, optionally attached to a unit or lesson.</summary>
public sealed class Assessment : IAuditable
{
    public Guid Id { get; set; }

    public Guid CourseId { get; set; }

    public Guid? UnitId { get; set; }

    public Guid? LessonId { get; set; }

    public AssessmentKind Kind { get; set; }

    public required string Title { get; set; }

    public string Instructions { get; set; } = string.Empty;

    public ContentStatus Status { get; set; } = ContentStatus.Draft;

    public short? TimeLimitMinutes { get; set; }

    public DateTime? AvailableFromUtc { get; set; }

    public DateTime? DueAtUtc { get; set; }

    public byte? MaxAttempts { get; set; }

    public bool ShuffleQuestions { get; set; }

    public bool ShuffleOptions { get; set; }

    public ReviewPolicy ReviewPolicy { get; set; } = ReviewPolicy.AfterSubmit;

    public AttemptScoring AttemptScoring { get; set; } = AttemptScoring.Highest;

    public decimal? PassingPercent { get; set; }

    /// <summary>Sum of the points of its questions (kept in sync when the question list changes).</summary>
    public decimal MaxPoints { get; set; }

    public byte[] RowVersion { get; set; } = [];

    public DateTime CreatedAtUtc { get; set; }

    public DateTime UpdatedAtUtc { get; set; }

    public Course? Course { get; set; }

    public List<AssessmentQuestion> Questions { get; set; } = [];
}

public sealed class AssessmentQuestion
{
    public Guid AssessmentId { get; set; }

    public Guid QuestionId { get; set; }

    public int SortOrder { get; set; }

    public decimal Points { get; set; }

    public Question? Question { get; set; }
}

/// <summary>One student's try at an assessment. Its questions, order and points are frozen when it starts.</summary>
public sealed class Attempt
{
    public Guid Id { get; set; }

    public Guid AssessmentId { get; set; }

    public Guid EnrollmentId { get; set; }

    public Guid StudentId { get; set; }

    public short AttemptNumber { get; set; }

    public AttemptStatus Status { get; set; } = AttemptStatus.InProgress;

    public DateTime StartedAtUtc { get; set; }

    public DateTime? DeadlineAtUtc { get; set; }

    public DateTime? SubmittedAtUtc { get; set; }

    public decimal? Score { get; set; }

    public decimal MaxScore { get; set; }

    public byte[] RowVersion { get; set; } = [];

    public Assessment? Assessment { get; set; }

    public List<AttemptQuestion> Questions { get; set; } = [];
}

public sealed class AttemptQuestion
{
    public Guid AttemptId { get; set; }

    public Guid QuestionId { get; set; }

    public int SortOrder { get; set; }

    public decimal Points { get; set; }

    public Question? Question { get; set; }
}

public sealed class AttemptAnswer
{
    public Guid AttemptId { get; set; }

    public Guid QuestionId { get; set; }

    /// <summary>Null until the attempt is scored.</summary>
    public bool? IsCorrect { get; set; }

    public decimal? PointsAwarded { get; set; }

    public DateTime AnsweredAtUtc { get; set; }

    public List<AttemptAnswerOption> SelectedOptions { get; set; } = [];
}

public sealed class AttemptAnswerOption
{
    public Guid AttemptId { get; set; }

    public Guid QuestionId { get; set; }

    public Guid OptionId { get; set; }
}
