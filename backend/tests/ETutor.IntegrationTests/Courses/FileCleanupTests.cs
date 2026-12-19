using System.Net.Http.Headers;
using System.Text;
using ETutor.Application.Abstractions;
using ETutor.Application.Courses;
using ETutor.Application.Files;
using ETutor.Domain.Content;
using ETutor.Domain.Files;
using ETutor.Infrastructure.Persistence;
using ETutor.IntegrationTests.Infrastructure;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace ETutor.IntegrationTests.Courses;

[Collection(ApiTestGroup.Name)]
public sealed class FileCleanupTests(ApiFactory factory)
{
    private static readonly byte[] TinyPdf = Encoding.ASCII.GetBytes("%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n");

    private static async Task<Guid> UploadDocumentAsync(PublishedCourse course)
    {
        var file = new ByteArrayContent(TinyPdf);
        file.Headers.ContentType = new MediaTypeHeaderValue("application/pdf");
        using var content = new MultipartFormDataContent
        {
            { file, "file", "notes.pdf" },
            { new StringContent("Notes"), "title" },
            { new StringContent("false"), "isRequired" },
        };
        var lesson = await course.TeacherClient.ReadOkAsync<LessonDetailDto>(
            await course.TeacherClient.PostAsync($"/api/v1/teacher/lessons/{course.LessonId}/resources/document", content));
        return lesson.Resources.Last(resource => resource.Type == ResourceType.Document).Id; // newest is last
    }

    [Fact]
    public async Task Cleanup_RemovesUnusedOldFiles_AndStrayBytes_ButKeepsFilesInUse()
    {
        var course = await factory.PublishedCourseAsync();
        var keptResourceId = await UploadDocumentAsync(course);
        var removedResourceId = await UploadDocumentAsync(course);

        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var storage = scope.ServiceProvider.GetRequiredService<IFileStorage>();
        var kept = await db.LessonResources.Where(resource => resource.Id == keptResourceId).Select(resource => resource.File!).SingleAsync();
        var orphan = await db.LessonResources.Where(resource => resource.Id == removedResourceId).Select(resource => resource.File!).SingleAsync();

        // The second document's resource is deleted (as when its unit is deleted); its file row stays behind.
        await db.LessonResources.Where(resource => resource.Id == removedResourceId).ExecuteDeleteAsync();
        // Both files are two days old: past the grace period.
        var old = DateTime.UtcNow.AddDays(-2);
        await db.StoredFiles.Where(file => file.Id == kept.Id || file.Id == orphan.Id)
            .ExecuteUpdateAsync(setters => setters.SetProperty(file => file.CreatedAtUtc, old));
        // Bytes without any row (a failed upload), also old.
        var strayKey = await storage.SaveAsync(new MemoryStream(TinyPdf), ".pdf", CancellationToken.None);
        var root = factory.Services.GetRequiredService<Microsoft.Extensions.Configuration.IConfiguration>()["FileStorage:RootPath"]!;
        File.SetLastWriteTimeUtc(Path.Combine(root, strayKey), old);
        // A recent stray (an upload in progress) must survive.
        var freshKey = await storage.SaveAsync(new MemoryStream(TinyPdf), ".pdf", CancellationToken.None);

        var result = await scope.ServiceProvider.GetRequiredService<FileCleanupService>().RunAsync(CancellationToken.None);

        Assert.True(result.OrphanFiles >= 1);
        Assert.True(result.StrayObjects >= 1);
        Assert.False(await db.StoredFiles.AnyAsync(file => file.Id == orphan.Id));
        Assert.False(File.Exists(Path.Combine(root, orphan.StorageKey)));
        Assert.True(await db.StoredFiles.AnyAsync(file => file.Id == kept.Id));
        Assert.True(File.Exists(Path.Combine(root, kept.StorageKey)));
        Assert.False(File.Exists(Path.Combine(root, strayKey)));
        Assert.True(File.Exists(Path.Combine(root, freshKey)));
    }
}
