using ETutor.Domain.Assessments;
using ETutor.Domain.Content;
using ETutor.Domain.Enrollments;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace ETutor.Infrastructure.Persistence.Configurations;

// Unit/lesson links on questions and assessments are NO ACTION: a unit delete cascades to its lessons, so SET NULL on
// both would give SQL Server two paths into one table. Deleting a draft unit or lesson clears these links first.

internal sealed class TopicConfiguration : IEntityTypeConfiguration<Topic>
{
    public void Configure(EntityTypeBuilder<Topic> builder)
    {
        builder.ToTable("Topics");
        builder.HasKey(topic => topic.Id);
        builder.Property(topic => topic.Name).HasMaxLength(100);
        builder.HasOne(topic => topic.Course).WithMany().HasForeignKey(topic => topic.CourseId);
        builder.HasIndex(topic => new { topic.CourseId, topic.Name }).IsUnique();
    }
}

internal sealed class QuestionConfiguration : IEntityTypeConfiguration<Question>
{
    public void Configure(EntityTypeBuilder<Question> builder)
    {
        builder.ToTable("Questions", table =>
        {
            table.HasCheckConstraint("CK_Questions_Type", "[Type] IN (1, 2, 3)");
            table.HasCheckConstraint("CK_Questions_Status", "[Status] IN (1, 2)");
            table.HasCheckConstraint("CK_Questions_Difficulty", "[Difficulty] IN (1, 2, 3)");
            table.HasCheckConstraint("CK_Questions_DefaultPoints", "[DefaultPoints] > 0");
        });
        builder.HasKey(question => question.Id);
        builder.Property(question => question.Type).HasConversion<byte>();
        builder.Property(question => question.Status).HasConversion<byte>();
        builder.Property(question => question.Difficulty).HasConversion<byte>();
        builder.Property(question => question.Stem).HasMaxLength(4000);
        builder.Property(question => question.Explanation).HasMaxLength(4000);
        builder.Property(question => question.DefaultPoints).HasPrecision(6, 2);
        builder.Property(question => question.CreatedAtUtc).HasColumnType("datetime2(0)");
        builder.Property(question => question.UpdatedAtUtc).HasColumnType("datetime2(0)");

        builder.HasOne(question => question.Course).WithMany().HasForeignKey(question => question.CourseId);
        builder.HasOne<Unit>().WithMany().HasForeignKey(question => question.UnitId).OnDelete(DeleteBehavior.NoAction);
        builder.HasOne<Lesson>().WithMany().HasForeignKey(question => question.LessonId).OnDelete(DeleteBehavior.NoAction);
        builder.HasOne(question => question.Topic).WithMany().HasForeignKey(question => question.TopicId).OnDelete(DeleteBehavior.SetNull);
        builder.HasMany(question => question.Options).WithOne().HasForeignKey(option => option.QuestionId)
            .OnDelete(DeleteBehavior.Cascade).HasAnnotation(AppDbContext.CascadeAnnotation, true);

        builder.HasIndex(question => new { question.CourseId, question.Status });
        builder.HasIndex(question => question.TopicId);
    }
}

internal sealed class QuestionOptionConfiguration : IEntityTypeConfiguration<QuestionOption>
{
    public void Configure(EntityTypeBuilder<QuestionOption> builder)
    {
        builder.ToTable("QuestionOptions");
        builder.HasKey(option => option.Id);
        builder.Property(option => option.Text).HasMaxLength(1000);
        builder.HasIndex(option => new { option.QuestionId, option.SortOrder });
    }
}

internal sealed class AssessmentConfiguration : IEntityTypeConfiguration<Assessment>
{
    public void Configure(EntityTypeBuilder<Assessment> builder)
    {
        builder.ToTable("Assessments", table =>
        {
            table.HasCheckConstraint("CK_Assessments_Kind", "[Kind] IN (1, 2, 3)");
            table.HasCheckConstraint("CK_Assessments_Status", "[Status] IN (0, 1, 2)");
            table.HasCheckConstraint("CK_Assessments_ReviewPolicy", "[ReviewPolicy] IN (1, 2, 3)");
            table.HasCheckConstraint("CK_Assessments_AttemptScoring", "[AttemptScoring] IN (1, 2)");
            table.HasCheckConstraint("CK_Assessments_Window", "[AvailableFromUtc] IS NULL OR [DueAtUtc] IS NULL OR [AvailableFromUtc] < [DueAtUtc]");
            // Drafts may have no questions yet; quizzes and exams are published only with points.
            table.HasCheckConstraint("CK_Assessments_MaxPoints", "[Kind] = 3 OR [Status] = 0 OR [MaxPoints] > 0");
            table.HasCheckConstraint("CK_Assessments_Limits",
                "([TimeLimitMinutes] IS NULL OR [TimeLimitMinutes] > 0) AND ([MaxAttempts] IS NULL OR [MaxAttempts] > 0) " +
                "AND ([PassingPercent] IS NULL OR [PassingPercent] BETWEEN 0 AND 100)");
        });
        builder.HasKey(assessment => assessment.Id);
        builder.Property(assessment => assessment.Kind).HasConversion<byte>();
        builder.Property(assessment => assessment.Status).HasConversion<byte>();
        builder.Property(assessment => assessment.ReviewPolicy).HasConversion<byte>();
        builder.Property(assessment => assessment.AttemptScoring).HasConversion<byte>();
        builder.Property(assessment => assessment.Title).HasMaxLength(ColumnLengths.Title);
        builder.Property(assessment => assessment.Instructions).HasMaxLength(4000);
        builder.Property(assessment => assessment.PassingPercent).HasPrecision(5, 2);
        builder.Property(assessment => assessment.MaxPoints).HasPrecision(8, 2);
        builder.Property(assessment => assessment.AvailableFromUtc).HasColumnType("datetime2(0)");
        builder.Property(assessment => assessment.DueAtUtc).HasColumnType("datetime2(0)");
        builder.Property(assessment => assessment.CreatedAtUtc).HasColumnType("datetime2(0)");
        builder.Property(assessment => assessment.UpdatedAtUtc).HasColumnType("datetime2(0)");
        builder.Property(assessment => assessment.RowVersion).IsRowVersion();

        builder.HasOne(assessment => assessment.Course).WithMany().HasForeignKey(assessment => assessment.CourseId);
        builder.HasOne<Unit>().WithMany().HasForeignKey(assessment => assessment.UnitId).OnDelete(DeleteBehavior.NoAction);
        builder.HasOne<Lesson>().WithMany().HasForeignKey(assessment => assessment.LessonId).OnDelete(DeleteBehavior.NoAction);
        builder.HasMany(assessment => assessment.Questions).WithOne().HasForeignKey(item => item.AssessmentId)
            .OnDelete(DeleteBehavior.Cascade).HasAnnotation(AppDbContext.CascadeAnnotation, true);

        builder.HasIndex(assessment => new { assessment.CourseId, assessment.Status });
    }
}

internal sealed class AssessmentQuestionConfiguration : IEntityTypeConfiguration<AssessmentQuestion>
{
    public void Configure(EntityTypeBuilder<AssessmentQuestion> builder)
    {
        builder.ToTable("AssessmentQuestions", table => table.HasCheckConstraint("CK_AssessmentQuestions_Points", "[Points] > 0"));
        builder.HasKey(item => new { item.AssessmentId, item.QuestionId });
        builder.Property(item => item.Points).HasPrecision(6, 2);
        builder.HasOne(item => item.Question).WithMany().HasForeignKey(item => item.QuestionId);
        builder.HasIndex(item => item.QuestionId);
    }
}

internal sealed class AttemptConfiguration : IEntityTypeConfiguration<Attempt>
{
    public void Configure(EntityTypeBuilder<Attempt> builder)
    {
        builder.ToTable("Attempts", table =>
        {
            table.HasCheckConstraint("CK_Attempts_Status", "[Status] IN (1, 2, 3)");
            table.HasCheckConstraint("CK_Attempts_Number", "[AttemptNumber] > 0");
        });
        builder.HasKey(attempt => attempt.Id);
        builder.Property(attempt => attempt.Status).HasConversion<byte>();
        builder.Property(attempt => attempt.Score).HasPrecision(8, 2);
        builder.Property(attempt => attempt.MaxScore).HasPrecision(8, 2);
        builder.Property(attempt => attempt.StartedAtUtc).HasColumnType("datetime2(0)");
        builder.Property(attempt => attempt.DeadlineAtUtc).HasColumnType("datetime2(0)");
        builder.Property(attempt => attempt.SubmittedAtUtc).HasColumnType("datetime2(0)");
        builder.Property(attempt => attempt.RowVersion).IsRowVersion();

        builder.HasOne(attempt => attempt.Assessment).WithMany().HasForeignKey(attempt => attempt.AssessmentId);
        // (EnrollmentId, StudentId) → Enrollment(Id, StudentId): the attempt's student is the enrollment's student.
        builder.HasOne<Enrollment>().WithMany()
            .HasForeignKey(attempt => new { attempt.EnrollmentId, attempt.StudentId })
            .HasPrincipalKey(enrollment => new { enrollment.Id, enrollment.StudentId });
        builder.HasMany(attempt => attempt.Questions).WithOne().HasForeignKey(item => item.AttemptId)
            .OnDelete(DeleteBehavior.Cascade).HasAnnotation(AppDbContext.CascadeAnnotation, true);

        builder.HasIndex(attempt => new { attempt.AssessmentId, attempt.StudentId, attempt.AttemptNumber }).IsUnique();
        // One open attempt per student and assessment, even when "start" is tapped twice.
        builder.HasIndex(attempt => new { attempt.AssessmentId, attempt.StudentId })
            .IsUnique().HasFilter("[Status] = 1").HasDatabaseName("UX_Attempts_OneInProgress");
        builder.HasIndex(attempt => new { attempt.StudentId, attempt.Status });
    }
}

internal sealed class AttemptQuestionConfiguration : IEntityTypeConfiguration<AttemptQuestion>
{
    public void Configure(EntityTypeBuilder<AttemptQuestion> builder)
    {
        builder.ToTable("AttemptQuestions");
        builder.HasKey(item => new { item.AttemptId, item.QuestionId });
        builder.Property(item => item.Points).HasPrecision(6, 2);
        builder.HasOne(item => item.Question).WithMany().HasForeignKey(item => item.QuestionId);
        builder.HasIndex(item => item.QuestionId);
    }
}

internal sealed class AttemptAnswerConfiguration : IEntityTypeConfiguration<AttemptAnswer>
{
    public void Configure(EntityTypeBuilder<AttemptAnswer> builder)
    {
        builder.ToTable("AttemptAnswers");
        builder.HasKey(answer => new { answer.AttemptId, answer.QuestionId });
        builder.Property(answer => answer.PointsAwarded).HasPrecision(6, 2);
        builder.Property(answer => answer.AnsweredAtUtc).HasColumnType("datetime2(0)");
        // An answer belongs to a question of its own attempt.
        builder.HasOne<AttemptQuestion>().WithOne()
            .HasForeignKey<AttemptAnswer>(answer => new { answer.AttemptId, answer.QuestionId })
            .OnDelete(DeleteBehavior.Cascade).HasAnnotation(AppDbContext.CascadeAnnotation, true);
        builder.HasMany(answer => answer.SelectedOptions).WithOne()
            .HasForeignKey(option => new { option.AttemptId, option.QuestionId })
            .OnDelete(DeleteBehavior.Cascade).HasAnnotation(AppDbContext.CascadeAnnotation, true);
    }
}

internal sealed class AttemptAnswerOptionConfiguration : IEntityTypeConfiguration<AttemptAnswerOption>
{
    public void Configure(EntityTypeBuilder<AttemptAnswerOption> builder)
    {
        builder.ToTable("AttemptAnswerOptions");
        builder.HasKey(option => new { option.AttemptId, option.QuestionId, option.OptionId });
        builder.HasOne<QuestionOption>().WithMany().HasForeignKey(option => option.OptionId);
        builder.HasIndex(option => option.OptionId);
    }
}

internal sealed class AssignmentSubmissionConfiguration : IEntityTypeConfiguration<AssignmentSubmission>
{
    public void Configure(EntityTypeBuilder<AssignmentSubmission> builder)
    {
        builder.ToTable("AssignmentSubmissions", table =>
        {
            table.HasCheckConstraint("CK_AssignmentSubmissions_Status", "[Status] IN (1, 2, 3)");
            table.HasCheckConstraint("CK_AssignmentSubmissions_Grade", "[Grade] IS NULL OR [Grade] >= 0");
            // Graded work has a grade; a draft was never handed in.
            table.HasCheckConstraint("CK_AssignmentSubmissions_Graded", "[Status] <> 3 OR ([Grade] IS NOT NULL AND [GradedAtUtc] IS NOT NULL)");
            table.HasCheckConstraint("CK_AssignmentSubmissions_Submitted", "[Status] = 1 OR [SubmittedAtUtc] IS NOT NULL");
        });
        builder.HasKey(submission => submission.Id);
        builder.Property(submission => submission.Status).HasConversion<byte>();
        builder.Property(submission => submission.BodyText).HasMaxLength(AssignmentRules.BodyMax);
        builder.Property(submission => submission.Feedback).HasMaxLength(AssignmentRules.FeedbackMax);
        builder.Property(submission => submission.Grade).HasPrecision(8, 2);
        builder.Property(submission => submission.SubmittedAtUtc).HasColumnType("datetime2(0)");
        builder.Property(submission => submission.GradedAtUtc).HasColumnType("datetime2(0)");
        builder.Property(submission => submission.CreatedAtUtc).HasColumnType("datetime2(0)");
        builder.Property(submission => submission.UpdatedAtUtc).HasColumnType("datetime2(0)");
        builder.Property(submission => submission.RowVersion).IsRowVersion();

        builder.HasOne(submission => submission.Assessment).WithMany().HasForeignKey(submission => submission.AssessmentId);
        // (EnrollmentId, StudentId) → Enrollment(Id, StudentId), as for attempts.
        builder.HasOne<Enrollment>().WithMany()
            .HasForeignKey(submission => new { submission.EnrollmentId, submission.StudentId })
            .HasPrincipalKey(enrollment => new { enrollment.Id, enrollment.StudentId });
        builder.HasMany(submission => submission.Files).WithOne().HasForeignKey(file => file.SubmissionId)
            .OnDelete(DeleteBehavior.Cascade).HasAnnotation(AppDbContext.CascadeAnnotation, true);

        builder.HasIndex(submission => new { submission.AssessmentId, submission.StudentId }).IsUnique();
        builder.HasIndex(submission => new { submission.StudentId, submission.Status });
        builder.HasIndex(submission => new { submission.AssessmentId, submission.Status });
    }
}

internal sealed class SubmissionFileConfiguration : IEntityTypeConfiguration<SubmissionFile>
{
    public void Configure(EntityTypeBuilder<SubmissionFile> builder)
    {
        builder.ToTable("SubmissionFiles");
        builder.HasKey(item => new { item.SubmissionId, item.FileId });
        builder.HasOne(item => item.File).WithMany().HasForeignKey(item => item.FileId);
        // A stored file belongs to one submission.
        builder.HasIndex(item => item.FileId).IsUnique();
    }
}
