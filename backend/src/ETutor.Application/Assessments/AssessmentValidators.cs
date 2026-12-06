using ETutor.Domain.Assessments;
using FluentValidation;

namespace ETutor.Application.Assessments;

internal static class AssessmentLimits
{
    public const int TopicNameMax = 100;
    public const int StemMax = 4000;
    public const int OptionTextMax = 1000;
    public const int TitleMax = 200;
    public const int InstructionsMax = 4000;
    public const decimal MaxPointsPerQuestion = 100m;
    public const int MaxQuestionsPerAssessment = 200;
    public const short MaxTimeLimitMinutes = 600;
}

internal sealed class TopicRequestValidator : AbstractValidator<TopicRequest>
{
    public TopicRequestValidator() => RuleFor(request => request.Name).NotEmpty().MaximumLength(AssessmentLimits.TopicNameMax);
}

internal sealed class QuestionRequestValidator : AbstractValidator<QuestionRequest>
{
    public QuestionRequestValidator()
    {
        RuleFor(request => request.Type).IsInEnum();
        RuleFor(request => request.Difficulty).IsInEnum();
        RuleFor(request => request.Stem).NotEmpty().MaximumLength(AssessmentLimits.StemMax);
        RuleFor(request => request.Explanation).MaximumLength(AssessmentLimits.StemMax);
        RuleFor(request => request.DefaultPoints).GreaterThan(0).LessThanOrEqualTo(AssessmentLimits.MaxPointsPerQuestion)
            .PrecisionScale(6, 2, ignoreTrailingZeros: true);
        RuleFor(request => request.Options).NotNull();
        RuleForEach(request => request.Options).ChildRules(option =>
            option.RuleFor(item => item.Text).NotEmpty().MaximumLength(AssessmentLimits.OptionTextMax));
    }
}

internal sealed class AssessmentRequestValidator : AbstractValidator<AssessmentRequest>
{
    public AssessmentRequestValidator()
    {
        RuleFor(request => request.Kind).IsInEnum()
            .NotEqual(AssessmentKind.Assignment).WithMessage("Assignments have their own endpoints (/assignments).");
        RuleFor(request => request.Title).NotEmpty().MaximumLength(AssessmentLimits.TitleMax);
        RuleFor(request => request.Instructions).NotNull().MaximumLength(AssessmentLimits.InstructionsMax);
        RuleFor(request => request.TimeLimitMinutes).InclusiveBetween((short)1, AssessmentLimits.MaxTimeLimitMinutes)
            .When(request => request.TimeLimitMinutes is not null);
        RuleFor(request => request.MaxAttempts).GreaterThan((byte)0).When(request => request.MaxAttempts is not null);
        RuleFor(request => request.PassingPercent).InclusiveBetween(0m, 100m).When(request => request.PassingPercent is not null);
        RuleFor(request => request.ReviewPolicy).IsInEnum();
        RuleFor(request => request.AttemptScoring).IsInEnum();
        RuleFor(request => request.DueAtUtc).GreaterThan(request => request.AvailableFromUtc)
            .When(request => request.AvailableFromUtc is not null && request.DueAtUtc is not null)
            .WithMessage("The due date must be after the start of availability.");
    }
}

internal sealed class AssessmentQuestionsRequestValidator : AbstractValidator<AssessmentQuestionsRequest>
{
    public AssessmentQuestionsRequestValidator()
    {
        RuleFor(request => request.Questions).NotNull()
            .Must(questions => questions.Count <= AssessmentLimits.MaxQuestionsPerAssessment)
            .WithMessage($"At most {AssessmentLimits.MaxQuestionsPerAssessment} questions.")
            .Must(questions => questions.Select(item => item.QuestionId).Distinct().Count() == questions.Count)
            .WithMessage("Each question can appear once.");
        RuleForEach(request => request.Questions).ChildRules(item =>
            item.RuleFor(question => question.Points).GreaterThan(0).LessThanOrEqualTo(AssessmentLimits.MaxPointsPerQuestion)
                .When(question => question.Points is not null));
    }
}

internal sealed class AnswerRequestValidator : AbstractValidator<AnswerRequest>
{
    public AnswerRequestValidator() => RuleFor(request => request.OptionIds).NotNull()
        .Must(ids => ids.Count <= AssessmentRules.MaxOptions && ids.Distinct().Count() == ids.Count)
        .WithMessage("Choose each option at most once.");
}
