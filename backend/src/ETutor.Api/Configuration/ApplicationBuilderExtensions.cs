using ETutor.Api.Common;
using ETutor.Api.ErrorHandling;
using ETutor.Application.Common;
using Microsoft.Extensions.Options;
using Serilog;

namespace ETutor.Api.Configuration;

internal static class ApplicationBuilderExtensions
{
    public static WebApplication UseApiPipeline(this WebApplication app)
    {
        // First, so logging, HTTPS redirection and rate limiting see the real client (L7).
        if (app.Configuration.GetValue<bool>($"{ForwardedHeadersSettings.SectionName}:{nameof(ForwardedHeadersSettings.Enabled)}"))
        {
            app.UseForwardedHeaders();
        }

        app.UseExceptionHandler();
        app.UseStatusCodePages(WriteEmptyErrorResponseAsync);
        app.UseSerilogRequestLogging(options =>
        {
            options.GetLevel = (context, _, exception) => exception is not null || context.Response.StatusCode >= 500
                ? Serilog.Events.LogEventLevel.Error
                : Serilog.Events.LogEventLevel.Information;
            options.EnrichDiagnosticContext = (diagnostics, context) =>
                diagnostics.Set("RouteTemplate", (context.GetEndpoint() as RouteEndpoint)?.RoutePattern.RawText ?? "(none)");
        });
        app.Use(AddResponseHeadersAsync);

        if (!app.Environment.IsDevelopment() && !app.Environment.IsEnvironment("Testing"))
        {
            app.UseHsts();
            app.UseHttpsRedirection();
        }

        // Development only. Before authentication: the deny-by-default fallback would otherwise answer 401.
        if (app.Environment.IsDevelopment())
        {
            var productName = app.Services.GetRequiredService<IOptions<BrandingOptions>>().Value.ProductName;
            app.UseSwaggerUI(options =>
            {
                options.SwaggerEndpoint("/openapi/v1.json", $"{productName} API v1");
                options.DocumentTitle = $"{productName} API";
            });
        }

        // The web app's files, before authentication (they are public; the API calls they make are not).
        app.UseWebApp();

        app.UseRequestLocalization();
        app.UseCors(ServiceCollectionExtensions.CorsPolicyName);
        app.UseAuthentication();
        app.UseRateLimiter();
        app.UseAuthorization();

        // Authorization is deny-by-default (fallback policy); public endpoints opt out explicitly.
        app.MapControllers();
        app.MapHealthChecks("/health").AllowAnonymous();

        if (app.Environment.IsDevelopment())
        {
            app.MapOpenApi().AllowAnonymous();
        }

        return app;
    }

    /// <summary>
    /// Adds the trace ID and baseline security headers to every response. Responses are not cached and may not load
    /// anything unless the endpoint says otherwise (an action's own Cache-Control or Content-Security-Policy wins).
    /// </summary>
    private static Task AddResponseHeadersAsync(HttpContext context, Func<Task> next)
    {
        context.Response.OnStarting(() =>
        {
            var headers = context.Response.Headers;
            headers[HttpContextExtensions.TraceIdHeader] = context.GetTraceId();
            headers.XContentTypeOptions = "nosniff";
            headers.XFrameOptions = "DENY";
            if (!headers.ContainsKey("Referrer-Policy"))
            {
                headers["Referrer-Policy"] = "no-referrer";
            }

            if (!headers.ContainsKey("Cache-Control"))
            {
                headers.CacheControl = "no-store";
            }

            // Swagger UI (development only) needs its scripts and styles.
            if (!headers.ContainsKey("Content-Security-Policy") && !context.Request.Path.StartsWithSegments("/swagger"))
            {
                headers["Content-Security-Policy"] = "default-src 'none'; frame-ancestors 'none'";
            }

            return Task.CompletedTask;
        });
        return next();
    }

    /// <summary>Gives bodiless 4xx/5xx responses (unknown route, wrong method, …) the standard envelope.</summary>
    private static Task WriteEmptyErrorResponseAsync(Microsoft.AspNetCore.Diagnostics.StatusCodeContext statusContext)
    {
        var context = statusContext.HttpContext;
        var (code, message) = context.Response.StatusCode switch
        {
            StatusCodes.Status404NotFound => (ErrorCodes.Common.NotFound, "The requested resource was not found."),
            StatusCodes.Status405MethodNotAllowed => (ErrorCodes.Common.MethodNotAllowed, "This method is not allowed here."),
            StatusCodes.Status401Unauthorized => (ErrorCodes.Common.Unauthorized, "Authentication is required."),
            StatusCodes.Status403Forbidden => (ErrorCodes.Common.Forbidden, "You do not have access to this resource."),
            >= 500 => (ErrorCodes.Common.Unexpected, "An unexpected error occurred. Please try again later."),
            _ => (ErrorCodes.Common.BadRequest, "The request could not be processed."),
        };
        return ApiErrorWriter.WriteAsync(context, context.Response.StatusCode, code, message);
    }
}
