using ETutor.Domain.Content;
using ETutor.Domain.Enrollments;
using ETutor.Domain.Progress;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace ETutor.Infrastructure.Persistence.Configurations;

// Progress rows cascade from the content they measure (deleting a draft lesson or a resource removes its progress) and
// restrict on the enrollment, which is never deleted (terminal enrollments are kept as history). One cascade path each.

internal sealed class LessonProgressConfiguration : IEntityTypeConfiguration<LessonProgress>
{
    public void Configure(EntityTypeBuilder<LessonProgress> builder)
    {
        builder.ToTable("LessonProgress", table => table.HasCheckConstraint("CK_LessonProgress_Status", "[Status] IN (1, 2)"));
        builder.HasKey(progress => new { progress.EnrollmentId, progress.LessonId });
        builder.Property(progress => progress.Status).HasConversion<byte>();
        builder.Property(progress => progress.FirstOpenedAtUtc).HasColumnType("datetime2(0)");
        builder.Property(progress => progress.LastActivityAtUtc).HasColumnType("datetime2(0)");
        builder.Property(progress => progress.CompletedAtUtc).HasColumnType("datetime2(0)");

        builder.HasOne<Enrollment>().WithMany().HasForeignKey(progress => progress.EnrollmentId);
        builder.HasOne<Lesson>().WithMany().HasForeignKey(progress => progress.LessonId)
            .OnDelete(DeleteBehavior.Cascade).HasAnnotation(AppDbContext.CascadeAnnotation, true);
        builder.HasIndex(progress => progress.LessonId);
    }
}

internal sealed class ResourceProgressConfiguration : IEntityTypeConfiguration<ResourceProgress>
{
    public void Configure(EntityTypeBuilder<ResourceProgress> builder)
    {
        builder.ToTable("ResourceProgress", table => table.HasCheckConstraint(
            "CK_ResourceProgress_Coverage", "[CoveragePercent] BETWEEN 0 AND 100 AND [VideoPositionSeconds] >= 0"));
        builder.HasKey(progress => new { progress.EnrollmentId, progress.ResourceId });
        // 12-hour cap / 5-second buckets / 8 bits = 1080 bytes at most.
        builder.Property(progress => progress.WatchedBitmap).HasMaxLength(1080);
        builder.Property(progress => progress.CoveragePercent).HasPrecision(5, 2);
        builder.Property(progress => progress.LastActivityAtUtc).HasColumnType("datetime2(0)");
        builder.Property(progress => progress.CompletedAtUtc).HasColumnType("datetime2(0)");

        builder.HasOne<Enrollment>().WithMany().HasForeignKey(progress => progress.EnrollmentId);
        builder.HasOne<LessonResource>().WithMany().HasForeignKey(progress => progress.ResourceId)
            .OnDelete(DeleteBehavior.Cascade).HasAnnotation(AppDbContext.CascadeAnnotation, true);
        builder.HasIndex(progress => progress.ResourceId);
    }
}

internal sealed class EnrollmentDailyActivityConfiguration : IEntityTypeConfiguration<EnrollmentDailyActivity>
{
    public void Configure(EntityTypeBuilder<EnrollmentDailyActivity> builder)
    {
        builder.ToTable("EnrollmentDailyActivity", table => table.HasCheckConstraint(
            "CK_EnrollmentDailyActivity_NonNegative",
            "[ActiveSeconds] >= 0 AND [LessonsCompleted] >= 0 AND [AttemptsSubmitted] >= 0"));
        builder.HasKey(activity => new { activity.EnrollmentId, activity.ActivityDate });
        builder.HasOne<Enrollment>().WithMany().HasForeignKey(activity => activity.EnrollmentId);
    }
}
