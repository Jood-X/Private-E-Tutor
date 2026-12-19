using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

#pragma warning disable CA1814 // Prefer jagged arrays over multidimensional

namespace ETutor.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class OmaniBilingual : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.InsertData(
                table: "Curricula",
                columns: new[] { "Id", "Code", "IsActive", "Name", "SortOrder" },
                values: new object[] { 11, "om-bilingual", true, "{\"en\":\"Omani Bilingual Schools\",\"ar\":\"المدارس ثنائية اللغة (عُمان)\"}", 11 });

            migrationBuilder.InsertData(
                table: "AcademicYears",
                columns: new[] { "Id", "CurriculumId", "EndDate", "Label", "StartDate" },
                values: new object[] { 11, 11, new DateOnly(2027, 6, 30), "2026/2027", new DateOnly(2026, 8, 23) });

            migrationBuilder.InsertData(
                table: "CurriculumAvailabilities",
                columns: new[] { "CountryId", "CurriculumId" },
                values: new object[] { 7, 11 });

            migrationBuilder.InsertData(
                table: "GradeLevels",
                columns: new[] { "Id", "Code", "CurriculumId", "Name", "Ordinal" },
                values: new object[,]
                {
                    { 1110, "g10", 11, "{\"en\":\"Grade 10\",\"ar\":\"الصف العاشر\"}", (byte)10 },
                    { 1111, "g11", 11, "{\"en\":\"Grade 11\",\"ar\":\"الصف الحادي عشر\"}", (byte)11 },
                    { 1112, "g12", 11, "{\"en\":\"Grade 12\",\"ar\":\"الصف الثاني عشر\"}", (byte)12 }
                });

            migrationBuilder.InsertData(
                table: "GradeSubjects",
                columns: new[] { "GradeLevelId", "SubjectId" },
                values: new object[,]
                {
                    { 1110, 1 },
                    { 1110, 2 },
                    { 1110, 3 },
                    { 1110, 4 },
                    { 1110, 5 },
                    { 1110, 6 },
                    { 1110, 7 },
                    { 1110, 8 },
                    { 1110, 9 },
                    { 1110, 10 },
                    { 1110, 11 },
                    { 1110, 12 },
                    { 1111, 1 },
                    { 1111, 2 },
                    { 1111, 3 },
                    { 1111, 4 },
                    { 1111, 5 },
                    { 1111, 6 },
                    { 1111, 7 },
                    { 1111, 8 },
                    { 1111, 9 },
                    { 1111, 10 },
                    { 1111, 11 },
                    { 1111, 12 },
                    { 1112, 1 },
                    { 1112, 2 },
                    { 1112, 3 },
                    { 1112, 4 },
                    { 1112, 5 },
                    { 1112, 6 },
                    { 1112, 7 },
                    { 1112, 8 },
                    { 1112, 9 },
                    { 1112, 10 },
                    { 1112, 11 },
                    { 1112, 12 }
                });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DeleteData(
                table: "AcademicYears",
                keyColumn: "Id",
                keyValue: 11);

            migrationBuilder.DeleteData(
                table: "CurriculumAvailabilities",
                keyColumns: new[] { "CountryId", "CurriculumId" },
                keyValues: new object[] { 7, 11 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1110, 1 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1110, 2 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1110, 3 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1110, 4 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1110, 5 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1110, 6 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1110, 7 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1110, 8 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1110, 9 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1110, 10 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1110, 11 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1110, 12 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1111, 1 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1111, 2 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1111, 3 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1111, 4 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1111, 5 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1111, 6 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1111, 7 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1111, 8 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1111, 9 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1111, 10 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1111, 11 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1111, 12 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1112, 1 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1112, 2 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1112, 3 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1112, 4 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1112, 5 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1112, 6 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1112, 7 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1112, 8 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1112, 9 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1112, 10 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1112, 11 });

            migrationBuilder.DeleteData(
                table: "GradeSubjects",
                keyColumns: new[] { "GradeLevelId", "SubjectId" },
                keyValues: new object[] { 1112, 12 });

            migrationBuilder.DeleteData(
                table: "GradeLevels",
                keyColumn: "Id",
                keyValue: 1110);

            migrationBuilder.DeleteData(
                table: "GradeLevels",
                keyColumn: "Id",
                keyValue: 1111);

            migrationBuilder.DeleteData(
                table: "GradeLevels",
                keyColumn: "Id",
                keyValue: 1112);

            migrationBuilder.DeleteData(
                table: "Curricula",
                keyColumn: "Id",
                keyValue: 11);
        }
    }
}
