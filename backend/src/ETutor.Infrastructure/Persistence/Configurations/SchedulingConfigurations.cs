using ETutor.Domain.Content;
using ETutor.Domain.Scheduling;
using ETutor.Domain.Users;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;

namespace ETutor.Infrastructure.Persistence.Configurations;

internal sealed class TeacherAvailabilityRuleConfiguration : IEntityTypeConfiguration<TeacherAvailabilityRule>
{
    public void Configure(EntityTypeBuilder<TeacherAvailabilityRule> builder)
    {
        builder.ToTable("TeacherAvailabilityRules", table =>
        {
            table.HasCheckConstraint("CK_TeacherAvailabilityRules_Times", "[StartLocalTime] < [EndLocalTime]");
            table.HasCheckConstraint("CK_TeacherAvailabilityRules_Day", "[DayOfWeek] BETWEEN 0 AND 6");
            table.HasCheckConstraint("CK_TeacherAvailabilityRules_Effective", "[EffectiveTo] IS NULL OR [EffectiveTo] >= [EffectiveFrom]");
        });
        builder.HasKey(rule => rule.Id);
        builder.Property(rule => rule.DayOfWeek).HasConversion<byte>();
        builder.Property(rule => rule.StartLocalTime).HasColumnType("time(0)");
        builder.Property(rule => rule.EndLocalTime).HasColumnType("time(0)");
        builder.Property(rule => rule.TimeZoneId).HasMaxLength(ColumnLengths.TimeZoneId).IsUnicode(false);
        builder.HasOne<TeacherProfile>().WithMany().HasForeignKey(rule => rule.TeacherId);
        builder.HasIndex(rule => new { rule.TeacherId, rule.DayOfWeek });
    }
}

internal sealed class TeacherUnavailabilityConfiguration : IEntityTypeConfiguration<TeacherUnavailability>
{
    public void Configure(EntityTypeBuilder<TeacherUnavailability> builder)
    {
        builder.ToTable("TeacherUnavailability", table =>
            table.HasCheckConstraint("CK_TeacherUnavailability_Times", "[StartUtc] < [EndUtc]"));
        builder.HasKey(item => item.Id);
        builder.Property(item => item.StartUtc).HasColumnType("datetime2(0)");
        builder.Property(item => item.EndUtc).HasColumnType("datetime2(0)");
        builder.Property(item => item.Reason).HasMaxLength(200);
        builder.HasOne<TeacherProfile>().WithMany().HasForeignKey(item => item.TeacherId);
        builder.HasIndex(item => new { item.TeacherId, item.StartUtc });
    }
}

internal sealed class BookingRequestConfiguration : IEntityTypeConfiguration<BookingRequest>
{
    public void Configure(EntityTypeBuilder<BookingRequest> builder)
    {
        builder.ToTable("BookingRequests", table =>
        {
            table.HasCheckConstraint("CK_BookingRequests_Status", "[Status] IN (0, 1, 2, 3)");
            table.HasCheckConstraint("CK_BookingRequests_Mode", "[Mode] IN (1, 2)");
            table.HasCheckConstraint("CK_BookingRequests_Period", "[EndDate] >= [StartDate]");
        });
        builder.HasKey(request => request.Id);
        builder.Property(request => request.Status).HasConversion<byte>();
        builder.Property(request => request.Mode).HasConversion<byte>();
        builder.Property(request => request.TimeZoneId).HasMaxLength(ColumnLengths.TimeZoneId).IsUnicode(false);
        builder.Property(request => request.StudentNote).HasMaxLength(ColumnLengths.Note);
        builder.Property(request => request.DecisionNote).HasMaxLength(ColumnLengths.Note);
        builder.Property(request => request.RequestedAtUtc).HasColumnType("datetime2(0)");
        builder.Property(request => request.DecidedAtUtc).HasColumnType("datetime2(0)");
        builder.Property(request => request.RowVersion).IsRowVersion();

        builder.HasOne<TeacherProfile>().WithMany().HasForeignKey(request => request.TeacherId);
        builder.HasOne<StudentProfile>().WithMany().HasForeignKey(request => request.StudentId);
        // The booked course must belong to the teacher being booked (design 7.1).
        builder.HasOne<Course>().WithMany()
            .HasForeignKey(request => new { request.CourseId, request.TeacherId })
            .HasPrincipalKey(course => new { course.Id, course.TeacherId });
        builder.HasMany(request => request.Slots).WithOne().HasForeignKey(slot => slot.BookingRequestId)
            .OnDelete(DeleteBehavior.Cascade).HasAnnotation(AppDbContext.CascadeAnnotation, true);

        builder.HasIndex(request => new { request.TeacherId, request.Status, request.RequestedAtUtc });
        builder.HasIndex(request => new { request.StudentId, request.Status });
    }
}

internal sealed class BookingRequestSlotConfiguration : IEntityTypeConfiguration<BookingRequestSlot>
{
    public void Configure(EntityTypeBuilder<BookingRequestSlot> builder)
    {
        builder.ToTable("BookingRequestSlots", table =>
        {
            table.HasCheckConstraint("CK_BookingRequestSlots_Duration", "[DurationMinutes] IN (60, 120)");
            table.HasCheckConstraint("CK_BookingRequestSlots_Day", "[DayOfWeek] BETWEEN 0 AND 6");
        });
        builder.HasKey(slot => slot.Id);
        builder.Property(slot => slot.DayOfWeek).HasConversion<byte>();
        builder.Property(slot => slot.StartLocalTime).HasColumnType("time(0)");
        builder.HasIndex(slot => new { slot.BookingRequestId, slot.DayOfWeek, slot.StartLocalTime }).IsUnique();
    }
}

internal sealed class RecurringBookingConfiguration : IEntityTypeConfiguration<RecurringBooking>
{
    public void Configure(EntityTypeBuilder<RecurringBooking> builder)
    {
        builder.ToTable("RecurringBookings", table =>
        {
            table.HasCheckConstraint("CK_RecurringBookings_Duration", "[DurationMinutes] IN (60, 120)");
            table.HasCheckConstraint("CK_RecurringBookings_Status", "[Status] IN (1, 2)");
            table.HasCheckConstraint("CK_RecurringBookings_Mode", "[Mode] IN (1, 2)");
            table.HasCheckConstraint("CK_RecurringBookings_Period", "[EndDate] >= [StartDate]");
        });
        builder.HasKey(booking => booking.Id);
        builder.Property(booking => booking.DayOfWeek).HasConversion<byte>();
        builder.Property(booking => booking.StartLocalTime).HasColumnType("time(0)");
        builder.Property(booking => booking.TimeZoneId).HasMaxLength(ColumnLengths.TimeZoneId).IsUnicode(false);
        builder.Property(booking => booking.Status).HasConversion<byte>();
        builder.Property(booking => booking.Mode).HasConversion<byte>();
        builder.Property(booking => booking.MeetingUrl).HasMaxLength(ColumnLengths.Url);
        builder.Property(booking => booking.Location).HasMaxLength(300);

        builder.HasOne<BookingRequestSlot>().WithOne().HasForeignKey<RecurringBooking>(booking => booking.BookingRequestSlotId);
        builder.HasIndex(booking => booking.BookingRequestSlotId).IsUnique();
        builder.HasOne<TeacherProfile>().WithMany().HasForeignKey(booking => booking.TeacherId);
        builder.HasOne<StudentProfile>().WithMany().HasForeignKey(booking => booking.StudentId);
        builder.HasMany(booking => booking.Sessions).WithOne(session => session.RecurringBooking)
            .HasForeignKey(session => session.RecurringBookingId);
    }
}

internal sealed class LessonSessionConfiguration : IEntityTypeConfiguration<LessonSession>
{
    public void Configure(EntityTypeBuilder<LessonSession> builder)
    {
        builder.ToTable("LessonSessions", table =>
        {
            table.HasCheckConstraint("CK_LessonSessions_Status", "[Status] IN (1, 2, 3)");
            table.HasCheckConstraint("CK_LessonSessions_Times", "[StartUtc] < [EndUtc]");
        });
        builder.HasKey(session => session.Id);
        builder.Property(session => session.OriginalStartUtc).HasColumnType("datetime2(0)");
        builder.Property(session => session.StartUtc).HasColumnType("datetime2(0)");
        builder.Property(session => session.EndUtc).HasColumnType("datetime2(0)");
        builder.Property(session => session.Status).HasConversion<byte>();
        builder.Property(session => session.ChangeReason).HasMaxLength(300);
        builder.Property(session => session.RowVersion).IsRowVersion();

        builder.HasOne<TeacherProfile>().WithMany().HasForeignKey(session => session.TeacherId);
        builder.HasOne<StudentProfile>().WithMany().HasForeignKey(session => session.StudentId);
        builder.HasOne<UserProfile>().WithMany().HasForeignKey(session => session.ChangedByUserId);

        builder.HasIndex(session => new { session.RecurringBookingId, session.OriginalStartUtc }).IsUnique();
        builder.HasIndex(session => new { session.TeacherId, session.StartUtc });
        builder.HasIndex(session => new { session.StudentId, session.StartUtc });
    }
}

internal sealed class SlotReservationConfiguration : IEntityTypeConfiguration<SlotReservation>
{
    public void Configure(EntityTypeBuilder<SlotReservation> builder)
    {
        builder.ToTable("SlotReservations");
        // The double-booking guard: one row per person per 15-minute cell (design 7.2).
        builder.HasKey(reservation => new { reservation.UserId, reservation.SlotStartUtc });
        builder.Property(reservation => reservation.SlotStartUtc).HasColumnType("datetime2(0)");
        builder.HasOne<UserProfile>().WithMany().HasForeignKey(reservation => reservation.UserId);
        builder.HasOne<LessonSession>().WithMany().HasForeignKey(reservation => reservation.LessonSessionId)
            .OnDelete(DeleteBehavior.Cascade).HasAnnotation(AppDbContext.CascadeAnnotation, true);
        builder.HasIndex(reservation => reservation.LessonSessionId);
    }
}
