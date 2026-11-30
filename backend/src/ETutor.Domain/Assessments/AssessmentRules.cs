using ETutor.Domain.Content;

namespace ETutor.Domain.Assessments;

/// <summary>Pure assessment rules (database design section 8). Unit-tested; the server is the only place that scores.</summary>
public static class AssessmentRules
{
    /// <summary>Allowance for network latency when an answer or submit arrives just after the deadline.</summary>
    public static readonly TimeSpan Grace = TimeSpan.FromSeconds(30);

    public const int MinOptions = 2;
    public const int MaxOptions = 6;

    /// <summary>The attempt's deadline: the time limit from the start, but never after the due date.</summary>
    public static DateTime? Deadline(DateTime startedAtUtc, short? timeLimitMinutes, DateTime? dueAtUtc)
    {
        DateTime? byLimit = timeLimitMinutes is { } minutes ? startedAtUtc.AddMinutes(minutes) : null;
        return (byLimit, dueAtUtc) switch
        {
            ({ } limit, { } due) => limit < due ? limit : due,
            ({ } limit, null) => limit,
            (null, { } due) => due,
            _ => null,
        };
    }

    /// <summary>True once the deadline plus the grace period has passed (answers are refused, the attempt auto-submits).</summary>
    public static bool IsExpired(DateTime nowUtc, DateTime? deadlineUtc) => deadlineUtc is { } deadline && nowUtc > deadline + Grace;

    /// <summary>An assessment can be started inside its availability window.</summary>
    public static bool IsOpen(DateTime nowUtc, DateTime? availableFromUtc, DateTime? dueAtUtc) =>
        (availableFromUtc is null || nowUtc >= availableFromUtc) && (dueAtUtc is null || nowUtc < dueAtUtc);

    public static bool HasAttemptsLeft(int attemptsUsed, byte? maxAttempts) => maxAttempts is null || attemptsUsed < maxAttempts;

    /// <summary>
    /// All-or-nothing: the selection must equal the set of correct options exactly. No selection scores zero.
    /// (Partial credit for multiple choice would reward guessing every option.)
    /// </summary>
    public static (bool IsCorrect, decimal Points) Score(
        IReadOnlyCollection<Guid> correctOptionIds, IReadOnlyCollection<Guid> selectedOptionIds, decimal points)
    {
        ArgumentNullException.ThrowIfNull(correctOptionIds);
        ArgumentNullException.ThrowIfNull(selectedOptionIds);
        var correct = selectedOptionIds.Count > 0 && new HashSet<Guid>(selectedOptionIds).SetEquals(correctOptionIds);
        return (correct, correct ? points : 0m);
    }

    /// <summary>How many options a question of this type may select.</summary>
    public static bool IsValidSelectionCount(QuestionType type, int selected) => type switch
    {
        QuestionType.MultipleChoice => selected >= 0,
        _ => selected is 0 or 1,
    };

    public enum OptionsProblem
    {
        Count,
        CorrectCount,
    }

    /// <summary>Single choice and true/false need exactly one correct option (true/false exactly two options); multiple choice at least one.</summary>
    public static OptionsProblem? CheckOptions(QuestionType type, int optionCount, int correctCount)
    {
        var countOk = type == QuestionType.TrueFalse ? optionCount == 2 : optionCount is >= MinOptions and <= MaxOptions;
        if (!countOk)
        {
            return OptionsProblem.Count;
        }

        var correctOk = type == QuestionType.MultipleChoice ? correctCount >= 1 : correctCount == 1;
        return correctOk ? null : OptionsProblem.CorrectCount;
    }

    /// <summary>
    /// A deterministic permutation of 0..count-1 seeded from two IDs, so an attempt shows the same order every time
    /// without storing it (design: option shuffling seeded from AttemptId + QuestionId).
    /// </summary>
    public static int[] Shuffle(Guid first, Guid second, int count)
    {
        var order = Enumerable.Range(0, count).ToArray();
        if (count < 2)
        {
            return order;
        }

        Span<byte> bytes = stackalloc byte[16];
        first.TryWriteBytes(bytes);
        Span<byte> other = stackalloc byte[16];
        second.TryWriteBytes(other);
        var seed = 17;
        for (var i = 0; i < 16; i++)
        {
            seed = unchecked((seed * 31) + (bytes[i] ^ other[i]));
        }

        // Fisher–Yates with a small LCG: fully specified here, so the order never changes with runtime versions.
        var state = (uint)seed;
        for (var i = count - 1; i > 0; i--)
        {
            state = unchecked((state * 1664525u) + 1013904223u);
            var j = (int)(state % (uint)(i + 1));
            (order[i], order[j]) = (order[j], order[i]);
        }

        return order;
    }

    /// <summary>Whether a student may see correct answers and explanations for a submitted attempt.</summary>
    public static bool CanReview(ReviewPolicy policy, bool submitted, DateTime nowUtc, DateTime? dueAtUtc) => submitted && policy switch
    {
        ReviewPolicy.AfterSubmit => true,
        ReviewPolicy.AfterDueDate => dueAtUtc is null || nowUtc >= dueAtUtc,
        _ => false,
    };

    /// <summary>The score that counts for the student across submitted attempts.</summary>
    public static decimal? CountedScore(AttemptScoring scoring, IReadOnlyList<(int Number, decimal Score)> submitted)
    {
        ArgumentNullException.ThrowIfNull(submitted);
        if (submitted.Count == 0)
        {
            return null;
        }

        return scoring == AttemptScoring.Latest
            ? submitted.MaxBy(attempt => attempt.Number).Score
            : submitted.Max(attempt => attempt.Score);
    }

    public static decimal Percent(decimal score, decimal max) => max <= 0 ? 0m : Math.Round(score * 100m / max, 2);

    public enum StatusProblem
    {
        NoQuestions,
        HasAttempts,
        NotAllowed,
    }

    /// <summary>Publishing needs questions; once students have attempts it can't return to Draft (archive instead).</summary>
    public static StatusProblem? CheckStatusChange(ContentStatus from, ContentStatus to, int questionCount, bool hasAttempts) =>
        (from, to) switch
        {
            _ when from == to => null,
            (_, ContentStatus.Published) when questionCount == 0 => StatusProblem.NoQuestions,
            (ContentStatus.Draft or ContentStatus.Archived, ContentStatus.Published) => null,
            (ContentStatus.Published, ContentStatus.Archived) => null,
            (_, ContentStatus.Draft) when hasAttempts => StatusProblem.HasAttempts,
            (ContentStatus.Published or ContentStatus.Archived, ContentStatus.Draft) => null,
            _ => StatusProblem.NotAllowed,
        };
}
