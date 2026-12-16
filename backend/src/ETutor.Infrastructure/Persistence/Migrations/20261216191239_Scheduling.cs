using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace ETutor.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class Scheduling : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddUniqueConstraint(
                name: "AK_Courses_Id_TeacherId",
                table: "Courses",
                columns: new[] { "Id", "TeacherId" });

            migrationBuilder.CreateTable(
                name: "BookingRequests",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    TeacherId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    StudentId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    CourseId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    Status = table.Column<byte>(type: "tinyint", nullable: false),
                    StartDate = table.Column<DateOnly>(type: "date", nullable: false),
                    EndDate = table.Column<DateOnly>(type: "date", nullable: false),
                    TimeZoneId = table.Column<string>(type: "varchar(64)", unicode: false, maxLength: 64, nullable: false),
                    Mode = table.Column<byte>(type: "tinyint", nullable: false),
                    StudentNote = table.Column<string>(type: "nvarchar(500)", maxLength: 500, nullable: true),
                    DecisionNote = table.Column<string>(type: "nvarchar(500)", maxLength: 500, nullable: true),
                    RequestedAtUtc = table.Column<DateTime>(type: "datetime2(0)", nullable: false),
                    DecidedAtUtc = table.Column<DateTime>(type: "datetime2(0)", nullable: true),
                    RowVersion = table.Column<byte[]>(type: "rowversion", rowVersion: true, nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_BookingRequests", x => x.Id);
                    table.CheckConstraint("CK_BookingRequests_Mode", "[Mode] IN (1, 2)");
                    table.CheckConstraint("CK_BookingRequests_Period", "[EndDate] >= [StartDate]");
                    table.CheckConstraint("CK_BookingRequests_Status", "[Status] IN (0, 1, 2, 3)");
                    table.ForeignKey(
                        name: "FK_BookingRequests_Courses_CourseId_TeacherId",
                        columns: x => new { x.CourseId, x.TeacherId },
                        principalTable: "Courses",
                        principalColumns: new[] { "Id", "TeacherId" },
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_BookingRequests_StudentProfiles_StudentId",
                        column: x => x.StudentId,
                        principalTable: "StudentProfiles",
                        principalColumn: "UserId",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_BookingRequests_TeacherProfiles_TeacherId",
                        column: x => x.TeacherId,
                        principalTable: "TeacherProfiles",
                        principalColumn: "UserId",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "TeacherAvailabilityRules",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    TeacherId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    DayOfWeek = table.Column<byte>(type: "tinyint", nullable: false),
                    StartLocalTime = table.Column<TimeOnly>(type: "time(0)", nullable: false),
                    EndLocalTime = table.Column<TimeOnly>(type: "time(0)", nullable: false),
                    TimeZoneId = table.Column<string>(type: "varchar(64)", unicode: false, maxLength: 64, nullable: false),
                    EffectiveFrom = table.Column<DateOnly>(type: "date", nullable: false),
                    EffectiveTo = table.Column<DateOnly>(type: "date", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_TeacherAvailabilityRules", x => x.Id);
                    table.CheckConstraint("CK_TeacherAvailabilityRules_Day", "[DayOfWeek] BETWEEN 0 AND 6");
                    table.CheckConstraint("CK_TeacherAvailabilityRules_Effective", "[EffectiveTo] IS NULL OR [EffectiveTo] >= [EffectiveFrom]");
                    table.CheckConstraint("CK_TeacherAvailabilityRules_Times", "[StartLocalTime] < [EndLocalTime]");
                    table.ForeignKey(
                        name: "FK_TeacherAvailabilityRules_TeacherProfiles_TeacherId",
                        column: x => x.TeacherId,
                        principalTable: "TeacherProfiles",
                        principalColumn: "UserId",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "TeacherUnavailability",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    TeacherId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    StartUtc = table.Column<DateTime>(type: "datetime2(0)", nullable: false),
                    EndUtc = table.Column<DateTime>(type: "datetime2(0)", nullable: false),
                    Reason = table.Column<string>(type: "nvarchar(200)", maxLength: 200, nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_TeacherUnavailability", x => x.Id);
                    table.CheckConstraint("CK_TeacherUnavailability_Times", "[StartUtc] < [EndUtc]");
                    table.ForeignKey(
                        name: "FK_TeacherUnavailability_TeacherProfiles_TeacherId",
                        column: x => x.TeacherId,
                        principalTable: "TeacherProfiles",
                        principalColumn: "UserId",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "BookingRequestSlots",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    BookingRequestId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    DayOfWeek = table.Column<byte>(type: "tinyint", nullable: false),
                    StartLocalTime = table.Column<TimeOnly>(type: "time(0)", nullable: false),
                    DurationMinutes = table.Column<short>(type: "smallint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_BookingRequestSlots", x => x.Id);
                    table.CheckConstraint("CK_BookingRequestSlots_Day", "[DayOfWeek] BETWEEN 0 AND 6");
                    table.CheckConstraint("CK_BookingRequestSlots_Duration", "[DurationMinutes] IN (60, 120)");
                    table.ForeignKey(
                        name: "FK_BookingRequestSlots_BookingRequests_BookingRequestId",
                        column: x => x.BookingRequestId,
                        principalTable: "BookingRequests",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "RecurringBookings",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    BookingRequestSlotId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    TeacherId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    StudentId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    DayOfWeek = table.Column<byte>(type: "tinyint", nullable: false),
                    StartLocalTime = table.Column<TimeOnly>(type: "time(0)", nullable: false),
                    DurationMinutes = table.Column<short>(type: "smallint", nullable: false),
                    TimeZoneId = table.Column<string>(type: "varchar(64)", unicode: false, maxLength: 64, nullable: false),
                    StartDate = table.Column<DateOnly>(type: "date", nullable: false),
                    EndDate = table.Column<DateOnly>(type: "date", nullable: false),
                    Status = table.Column<byte>(type: "tinyint", nullable: false),
                    Mode = table.Column<byte>(type: "tinyint", nullable: false),
                    MeetingUrl = table.Column<string>(type: "nvarchar(500)", maxLength: 500, nullable: true),
                    Location = table.Column<string>(type: "nvarchar(300)", maxLength: 300, nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_RecurringBookings", x => x.Id);
                    table.CheckConstraint("CK_RecurringBookings_Duration", "[DurationMinutes] IN (60, 120)");
                    table.CheckConstraint("CK_RecurringBookings_Mode", "[Mode] IN (1, 2)");
                    table.CheckConstraint("CK_RecurringBookings_Period", "[EndDate] >= [StartDate]");
                    table.CheckConstraint("CK_RecurringBookings_Status", "[Status] IN (1, 2)");
                    table.ForeignKey(
                        name: "FK_RecurringBookings_BookingRequestSlots_BookingRequestSlotId",
                        column: x => x.BookingRequestSlotId,
                        principalTable: "BookingRequestSlots",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_RecurringBookings_StudentProfiles_StudentId",
                        column: x => x.StudentId,
                        principalTable: "StudentProfiles",
                        principalColumn: "UserId",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_RecurringBookings_TeacherProfiles_TeacherId",
                        column: x => x.TeacherId,
                        principalTable: "TeacherProfiles",
                        principalColumn: "UserId",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "LessonSessions",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    RecurringBookingId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    TeacherId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    StudentId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    OriginalStartUtc = table.Column<DateTime>(type: "datetime2(0)", nullable: false),
                    StartUtc = table.Column<DateTime>(type: "datetime2(0)", nullable: false),
                    EndUtc = table.Column<DateTime>(type: "datetime2(0)", nullable: false),
                    Status = table.Column<byte>(type: "tinyint", nullable: false),
                    ChangedByUserId = table.Column<Guid>(type: "uniqueidentifier", nullable: true),
                    ChangeReason = table.Column<string>(type: "nvarchar(300)", maxLength: 300, nullable: true),
                    RowVersion = table.Column<byte[]>(type: "rowversion", rowVersion: true, nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_LessonSessions", x => x.Id);
                    table.CheckConstraint("CK_LessonSessions_Status", "[Status] IN (1, 2, 3)");
                    table.CheckConstraint("CK_LessonSessions_Times", "[StartUtc] < [EndUtc]");
                    table.ForeignKey(
                        name: "FK_LessonSessions_RecurringBookings_RecurringBookingId",
                        column: x => x.RecurringBookingId,
                        principalTable: "RecurringBookings",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_LessonSessions_StudentProfiles_StudentId",
                        column: x => x.StudentId,
                        principalTable: "StudentProfiles",
                        principalColumn: "UserId",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_LessonSessions_TeacherProfiles_TeacherId",
                        column: x => x.TeacherId,
                        principalTable: "TeacherProfiles",
                        principalColumn: "UserId",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_LessonSessions_UserProfiles_ChangedByUserId",
                        column: x => x.ChangedByUserId,
                        principalTable: "UserProfiles",
                        principalColumn: "Id");
                });

            migrationBuilder.CreateTable(
                name: "SlotReservations",
                columns: table => new
                {
                    UserId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    SlotStartUtc = table.Column<DateTime>(type: "datetime2(0)", nullable: false),
                    LessonSessionId = table.Column<Guid>(type: "uniqueidentifier", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_SlotReservations", x => new { x.UserId, x.SlotStartUtc });
                    table.ForeignKey(
                        name: "FK_SlotReservations_LessonSessions_LessonSessionId",
                        column: x => x.LessonSessionId,
                        principalTable: "LessonSessions",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_SlotReservations_UserProfiles_UserId",
                        column: x => x.UserId,
                        principalTable: "UserProfiles",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateIndex(
                name: "IX_BookingRequests_CourseId_TeacherId",
                table: "BookingRequests",
                columns: new[] { "CourseId", "TeacherId" });

            migrationBuilder.CreateIndex(
                name: "IX_BookingRequests_StudentId_Status",
                table: "BookingRequests",
                columns: new[] { "StudentId", "Status" });

            migrationBuilder.CreateIndex(
                name: "IX_BookingRequests_TeacherId_Status_RequestedAtUtc",
                table: "BookingRequests",
                columns: new[] { "TeacherId", "Status", "RequestedAtUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_BookingRequestSlots_BookingRequestId_DayOfWeek_StartLocalTime",
                table: "BookingRequestSlots",
                columns: new[] { "BookingRequestId", "DayOfWeek", "StartLocalTime" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_LessonSessions_ChangedByUserId",
                table: "LessonSessions",
                column: "ChangedByUserId");

            migrationBuilder.CreateIndex(
                name: "IX_LessonSessions_RecurringBookingId_OriginalStartUtc",
                table: "LessonSessions",
                columns: new[] { "RecurringBookingId", "OriginalStartUtc" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_LessonSessions_StudentId_StartUtc",
                table: "LessonSessions",
                columns: new[] { "StudentId", "StartUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_LessonSessions_TeacherId_StartUtc",
                table: "LessonSessions",
                columns: new[] { "TeacherId", "StartUtc" });

            migrationBuilder.CreateIndex(
                name: "IX_RecurringBookings_BookingRequestSlotId",
                table: "RecurringBookings",
                column: "BookingRequestSlotId",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_RecurringBookings_StudentId",
                table: "RecurringBookings",
                column: "StudentId");

            migrationBuilder.CreateIndex(
                name: "IX_RecurringBookings_TeacherId",
                table: "RecurringBookings",
                column: "TeacherId");

            migrationBuilder.CreateIndex(
                name: "IX_SlotReservations_LessonSessionId",
                table: "SlotReservations",
                column: "LessonSessionId");

            migrationBuilder.CreateIndex(
                name: "IX_TeacherAvailabilityRules_TeacherId_DayOfWeek",
                table: "TeacherAvailabilityRules",
                columns: new[] { "TeacherId", "DayOfWeek" });

            migrationBuilder.CreateIndex(
                name: "IX_TeacherUnavailability_TeacherId_StartUtc",
                table: "TeacherUnavailability",
                columns: new[] { "TeacherId", "StartUtc" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "SlotReservations");

            migrationBuilder.DropTable(
                name: "TeacherAvailabilityRules");

            migrationBuilder.DropTable(
                name: "TeacherUnavailability");

            migrationBuilder.DropTable(
                name: "LessonSessions");

            migrationBuilder.DropTable(
                name: "RecurringBookings");

            migrationBuilder.DropTable(
                name: "BookingRequestSlots");

            migrationBuilder.DropTable(
                name: "BookingRequests");

            migrationBuilder.DropUniqueConstraint(
                name: "AK_Courses_Id_TeacherId",
                table: "Courses");
        }
    }
}
