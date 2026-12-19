using Microsoft.Extensions.FileProviders;

namespace ETutor.Api.Configuration;

/// <summary>
/// Serves the Flutter web app (students and the teacher dashboard, decision D43) from the API's own domain, so the
/// browser calls the API without cross-origin requests. Off unless <c>WebApp:RootPath</c> points at a
/// <c>flutter build web</c> output folder.
/// </summary>
internal static class WebAppHosting
{
    public const string SectionName = "WebApp";

    /// <summary>
    /// The web app's pages may run their own scripts and WebAssembly (the bundled renderer), show YouTube's player and
    /// call this API; nothing else, and no other site may frame them.
    /// </summary>
    public const string ContentSecurityPolicy =
        "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; "
        + "img-src 'self' data: blob: https://i.ytimg.com; font-src 'self' data:; "
        + "connect-src 'self' https://i.ytimg.com; "
        + "frame-src https://www.youtube-nocookie.com https://www.youtube.com; worker-src 'self' blob:; "
        + "media-src 'self' blob:; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'";

    /// <summary>YouTube refuses to play without a referrer, so the app's pages send their origin (no path).</summary>
    public const string ReferrerPolicy = "strict-origin-when-cross-origin";

    public static WebApplication UseWebApp(this WebApplication app)
    {
        var rootPath = app.Configuration[$"{SectionName}:RootPath"];
        if (string.IsNullOrWhiteSpace(rootPath))
        {
            return app;
        }

        var fullPath = Path.GetFullPath(rootPath, app.Environment.ContentRootPath);
        if (!File.Exists(Path.Combine(fullPath, "index.html")))
        {
            throw new InvalidOperationException(
                $"WebApp:RootPath '{fullPath}' has no index.html. Build the app with 'flutter build web' (docs/setup.md).");
        }

        var files = new PhysicalFileProvider(fullPath);
        app.UseDefaultFiles(new DefaultFilesOptions { FileProvider = files });
        app.UseStaticFiles(new StaticFileOptions
        {
            FileProvider = files,
            OnPrepareResponse = context =>
            {
                var headers = context.Context.Response.Headers;

                // File names don't change between releases, so the browser asks again each time (304 when unchanged).
                headers.CacheControl = "no-cache";
                headers["Content-Security-Policy"] = ContentSecurityPolicy;
                headers["Referrer-Policy"] = ReferrerPolicy;
            },
        });
        return app;
    }
}
