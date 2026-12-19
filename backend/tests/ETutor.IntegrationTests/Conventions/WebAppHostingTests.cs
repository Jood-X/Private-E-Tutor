using System.Net;
using ETutor.IntegrationTests.Infrastructure;
using Microsoft.AspNetCore.Hosting;

namespace ETutor.IntegrationTests.Conventions;

/// <summary>The API serving a (stand-in) Flutter web build from its own domain (D43).</summary>
public sealed class WebAppApiFactory : ApiFactory
{
    public static readonly string RootPath = CreateWebBuild();

    protected override string DatabaseSuffix => "_WebApp";

    protected override void ConfigureSettings(IWebHostBuilder builder) => builder.UseSetting("WebApp:RootPath", RootPath);

    private static string CreateWebBuild()
    {
        var folder = Path.Combine(Path.GetTempPath(), "etutor-integration-tests", "web-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(folder);
        File.WriteAllText(Path.Combine(folder, "index.html"), "<!DOCTYPE html><title>E-Tutor</title>");
        File.WriteAllText(Path.Combine(folder, "main.dart.js"), "console.log('app');");
        return folder;
    }
}

[CollectionDefinition(Name)]
public sealed class WebAppTestGroup : ICollectionFixture<WebAppApiFactory>
{
    public const string Name = "web-app";
}

[Collection(WebAppTestGroup.Name)]
public sealed class WebAppHostingTests(WebAppApiFactory factory)
{
    [Fact]
    public async Task TheWebApp_IsServedAtTheRoot_WithItsOwnCsp_AndRevalidatedCaching()
    {
        var client = factory.CreateClient();

        var page = await client.GetAsync("/");
        Assert.Equal(HttpStatusCode.OK, page.StatusCode);
        Assert.Equal("text/html", page.Content.Headers.ContentType?.MediaType);
        var csp = page.Headers.GetValues("Content-Security-Policy").Single();
        Assert.Contains("script-src 'self' 'wasm-unsafe-eval'", csp, StringComparison.Ordinal);
        Assert.Contains("frame-src https://www.youtube-nocookie.com", csp, StringComparison.Ordinal);
        Assert.Contains("frame-ancestors 'none'", csp, StringComparison.Ordinal);
        Assert.Equal("strict-origin-when-cross-origin", page.Headers.GetValues("Referrer-Policy").Single());
        Assert.True(page.Headers.CacheControl?.NoCache);
        Assert.Equal("nosniff", page.Headers.GetValues("X-Content-Type-Options").Single());

        var script = await client.GetAsync("/main.dart.js");
        Assert.Equal(HttpStatusCode.OK, script.StatusCode);
    }

    [Fact]
    public async Task ApiResponses_KeepTheStrictDefaults_AndStillNeedSignIn()
    {
        var client = factory.CreateClient();

        var catalog = await client.GetAsync("/api/v1/catalog/countries");
        Assert.Equal("default-src 'none'; frame-ancestors 'none'", catalog.Headers.GetValues("Content-Security-Policy").Single());
        Assert.Equal("no-referrer", catalog.Headers.GetValues("Referrer-Policy").Single());

        var me = await client.GetAsync("/api/v1/me");
        Assert.Equal(HttpStatusCode.Unauthorized, me.StatusCode);
    }
}
