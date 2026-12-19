using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

#pragma warning disable CA1814 // Prefer jagged arrays over multidimensional

namespace ETutor.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class TawjihiFields : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.UpdateData(
                table: "CurriculumStreams",
                keyColumn: "Id",
                keyValue: 1,
                columns: new[] { "Name", "SortOrder" },
                values: new object[] { "{\"en\":\"Scientific (previous system)\",\"ar\":\"العلمي (النظام السابق)\"}", 5 });

            migrationBuilder.UpdateData(
                table: "CurriculumStreams",
                keyColumn: "Id",
                keyValue: 2,
                columns: new[] { "Name", "SortOrder" },
                values: new object[] { "{\"en\":\"Literary (previous system)\",\"ar\":\"الأدبي (النظام السابق)\"}", 6 });

            migrationBuilder.InsertData(
                table: "CurriculumStreams",
                columns: new[] { "Id", "Code", "CurriculumId", "Name", "SortOrder" },
                values: new object[,]
                {
                    { 3, "health", 1, "{\"en\":\"Health\",\"ar\":\"الحقل الصحي\"}", 1 },
                    { 4, "stem", 1, "{\"en\":\"Science, Technology and Engineering\",\"ar\":\"حقل العلوم والتكنولوجيا والهندسة\"}", 2 },
                    { 5, "humanities", 1, "{\"en\":\"Languages, Humanities and Social Sciences\",\"ar\":\"حقل اللغات والعلوم الإنسانية والاجتماعية\"}", 3 },
                    { 6, "business", 1, "{\"en\":\"Business\",\"ar\":\"حقل الأعمال\"}", 4 }
                });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DeleteData(
                table: "CurriculumStreams",
                keyColumn: "Id",
                keyValue: 3);

            migrationBuilder.DeleteData(
                table: "CurriculumStreams",
                keyColumn: "Id",
                keyValue: 4);

            migrationBuilder.DeleteData(
                table: "CurriculumStreams",
                keyColumn: "Id",
                keyValue: 5);

            migrationBuilder.DeleteData(
                table: "CurriculumStreams",
                keyColumn: "Id",
                keyValue: 6);

            migrationBuilder.UpdateData(
                table: "CurriculumStreams",
                keyColumn: "Id",
                keyValue: 1,
                columns: new[] { "Name", "SortOrder" },
                values: new object[] { "{\"en\":\"Scientific\",\"ar\":\"العلمي\"}", 1 });

            migrationBuilder.UpdateData(
                table: "CurriculumStreams",
                keyColumn: "Id",
                keyValue: 2,
                columns: new[] { "Name", "SortOrder" },
                values: new object[] { "{\"en\":\"Literary\",\"ar\":\"الأدبي\"}", 2 });
        }
    }
}
