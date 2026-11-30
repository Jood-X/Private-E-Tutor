using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace ETutor.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class LearningProgress : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "EnrollmentDailyActivity",
                columns: table => new
                {
                    EnrollmentId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    ActivityDate = table.Column<DateOnly>(type: "date", nullable: false),
                    ActiveSeconds = table.Column<int>(type: "int", nullable: false),
                    LessonsCompleted = table.Column<short>(type: "smallint", nullable: false),
                    AttemptsSubmitted = table.Column<short>(type: "smallint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_EnrollmentDailyActivity", x => new { x.EnrollmentId, x.ActivityDate });
                    table.CheckConstraint("CK_EnrollmentDailyActivity_NonNegative", "[ActiveSeconds] >= 0 AND [LessonsCompleted] >= 0 AND [AttemptsSubmitted] >= 0");
                    table.ForeignKey(
                        name: "FK_EnrollmentDailyActivity_Enrollments_EnrollmentId",
                        column: x => x.EnrollmentId,
                        principalTable: "Enrollments",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "LessonProgress",
                columns: table => new
                {
                    EnrollmentId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    LessonId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    Status = table.Column<byte>(type: "tinyint", nullable: false),
                    FirstOpenedAtUtc = table.Column<DateTime>(type: "datetime2(0)", nullable: false),
                    LastActivityAtUtc = table.Column<DateTime>(type: "datetime2(0)", nullable: false),
                    CompletedAtUtc = table.Column<DateTime>(type: "datetime2(0)", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_LessonProgress", x => new { x.EnrollmentId, x.LessonId });
                    table.CheckConstraint("CK_LessonProgress_Status", "[Status] IN (1, 2)");
                    table.ForeignKey(
                        name: "FK_LessonProgress_Enrollments_EnrollmentId",
                        column: x => x.EnrollmentId,
                        principalTable: "Enrollments",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_LessonProgress_Lessons_LessonId",
                        column: x => x.LessonId,
                        principalTable: "Lessons",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "ResourceProgress",
                columns: table => new
                {
                    EnrollmentId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    ResourceId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    VideoPositionSeconds = table.Column<int>(type: "int", nullable: false),
                    WatchedBitmap = table.Column<byte[]>(type: "varbinary(1080)", maxLength: 1080, nullable: true),
                    CoveragePercent = table.Column<decimal>(type: "decimal(5,2)", precision: 5, scale: 2, nullable: false),
                    LastActivityAtUtc = table.Column<DateTime>(type: "datetime2(0)", nullable: false),
                    CompletedAtUtc = table.Column<DateTime>(type: "datetime2(0)", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_ResourceProgress", x => new { x.EnrollmentId, x.ResourceId });
                    table.CheckConstraint("CK_ResourceProgress_Coverage", "[CoveragePercent] BETWEEN 0 AND 100 AND [VideoPositionSeconds] >= 0");
                    table.ForeignKey(
                        name: "FK_ResourceProgress_Enrollments_EnrollmentId",
                        column: x => x.EnrollmentId,
                        principalTable: "Enrollments",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_ResourceProgress_LessonResources_ResourceId",
                        column: x => x.ResourceId,
                        principalTable: "LessonResources",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_LessonProgress_LessonId",
                table: "LessonProgress",
                column: "LessonId");

            migrationBuilder.CreateIndex(
                name: "IX_ResourceProgress_ResourceId",
                table: "ResourceProgress",
                column: "ResourceId");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "EnrollmentDailyActivity");

            migrationBuilder.DropTable(
                name: "LessonProgress");

            migrationBuilder.DropTable(
                name: "ResourceProgress");
        }
    }
}
