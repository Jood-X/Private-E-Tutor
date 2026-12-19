using ETutor.Api.Configuration;
using ETutor.Application;
using ETutor.Infrastructure;
using Serilog;

// Startup logger for failures before configuration is loaded. Deliberately not a "bootstrap"
// (reloadable) logger: that one can be frozen only once per process, which breaks test hosts.
Log.Logger = new LoggerConfiguration()
    .WriteTo.Console(formatProvider: System.Globalization.CultureInfo.InvariantCulture)
    .CreateLogger();

try
{
    var builder = WebApplication.CreateBuilder(args);

    builder.Services.AddSerilog((services, logger) => logger
        .ReadFrom.Configuration(builder.Configuration)
        .ReadFrom.Services(services)
        .Enrich.FromLogContext());

    // Request bodies are small JSON; only the upload endpoints allow more (their own [RequestSizeLimit]).
    builder.WebHost.ConfigureKestrel(options => options.Limits.MaxRequestBodySize = MaxJsonRequestBytes);

    builder.Services
        .AddApplication()
        .AddInfrastructure(builder.Configuration)
        .AddApiServices(builder.Configuration);

    // Development writes emails to a folder; production must really send them (D21).
    if (builder.Environment.IsProduction() && builder.Configuration["Email:Mode"] != "Smtp")
    {
        throw new InvalidOperationException("Email:Mode must be Smtp in production (see docs/setup.md).");
    }

    // Uploads must be scanned by a real scanner in production (L12).
    if (builder.Environment.IsProduction() && builder.Configuration["FileScanning:Mode"] != "ClamAv")
    {
        throw new InvalidOperationException("FileScanning:Mode must be ClamAv in production (see docs/setup.md).");
    }

    var app = builder.Build();

    if (args.Contains(DevSeedCommand.Name, StringComparer.Ordinal))
    {
        await DevSeedCommand.RunAsync(app);
        return;
    }

    if (args.Length > 0 && args[0] == TeachersCommand.Name)
    {
        Environment.ExitCode = await TeachersCommand.RunAsync(app, args[1..]);
        return;
    }

    if (args.Length > 0 && args[0] == StudentsCommand.Name)
    {
        Environment.ExitCode = await StudentsCommand.RunAsync(app, args[1..]);
        return;
    }

    app.UseApiPipeline();
    await app.RunAsync();
}
catch (Exception exception) when (exception is not HostAbortedException)
{
    Log.Fatal(exception, "Application terminated unexpectedly");
    throw;
}
finally
{
    await Log.CloseAndFlushAsync();
}

/// <summary>Entry point; public so integration tests can host the API with WebApplicationFactory.</summary>
public partial class Program
{
    /// <summary>Largest request body outside the upload endpoints (1 MB).</summary>
    public const long MaxJsonRequestBytes = 1024 * 1024;
}
