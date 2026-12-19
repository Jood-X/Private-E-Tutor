using ETutor.Application.Files;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

namespace ETutor.Infrastructure.Files;

public sealed class FileCleanupOptions
{
    public const string SectionName = "FileCleanup";

    public bool Enabled { get; init; } = true;

    /// <summary>Delay after startup before the first run, so startup stays fast.</summary>
    public TimeSpan FirstRunDelay { get; init; } = TimeSpan.FromMinutes(5);

    public TimeSpan Interval { get; init; } = TimeSpan.FromHours(24);
}

/// <summary>Daily video re-check (L15); same schedule settings as the file cleanup.</summary>
public sealed class VideoRecheckOptions
{
    public const string SectionName = "VideoRecheck";

    public bool Enabled { get; init; } = true;

    public TimeSpan FirstRunDelay { get; init; } = TimeSpan.FromMinutes(10);

    public TimeSpan Interval { get; init; } = TimeSpan.FromHours(24);
}

/// <summary>Runs <see cref="FileCleanupService"/> once a day. A failed run is logged and retried next time.</summary>
internal sealed class FileCleanupWorker(IServiceScopeFactory scopes, IOptions<FileCleanupOptions> options, TimeProvider time, ILogger<FileCleanupWorker> logger)
    : DailyJobWorker(scopes, time, logger)
{
    protected override (bool Enabled, TimeSpan FirstRunDelay, TimeSpan Interval) Schedule =>
        (options.Value.Enabled, options.Value.FirstRunDelay, options.Value.Interval);

    protected override Task RunOnceAsync(IServiceProvider services, CancellationToken cancellationToken) =>
        services.GetRequiredService<FileCleanupService>().RunAsync(cancellationToken);
}

/// <summary>Runs <see cref="ETutor.Application.Videos.VideoRecheckService"/> once a day.</summary>
internal sealed class VideoRecheckWorker(IServiceScopeFactory scopes, IOptions<VideoRecheckOptions> options, TimeProvider time, ILogger<VideoRecheckWorker> logger)
    : DailyJobWorker(scopes, time, logger)
{
    protected override (bool Enabled, TimeSpan FirstRunDelay, TimeSpan Interval) Schedule =>
        (options.Value.Enabled, options.Value.FirstRunDelay, options.Value.Interval);

    protected override Task RunOnceAsync(IServiceProvider services, CancellationToken cancellationToken) =>
        services.GetRequiredService<ETutor.Application.Videos.VideoRecheckService>().RunAsync(cancellationToken);
}

/// <summary>A background job that runs once after a delay and then at a fixed interval. A failed run is logged and retried next time.</summary>
internal abstract partial class DailyJobWorker(IServiceScopeFactory scopes, TimeProvider time, ILogger logger) : BackgroundService
{
    protected abstract (bool Enabled, TimeSpan FirstRunDelay, TimeSpan Interval) Schedule { get; }

    protected abstract Task RunOnceAsync(IServiceProvider services, CancellationToken cancellationToken);

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        var settings = Schedule;
        if (!settings.Enabled)
        {
            return;
        }

        try
        {
            await Task.Delay(settings.FirstRunDelay, time, stoppingToken);
            using var timer = new PeriodicTimer(settings.Interval, time);
            do
            {
                try
                {
                    await using var scope = scopes.CreateAsyncScope();
                    await RunOnceAsync(scope.ServiceProvider, stoppingToken);
                }
                catch (Exception exception) when (exception is not OperationCanceledException)
                {
                    LogFailed(logger, exception, GetType().Name);
                }
            }
            while (await timer.WaitForNextTickAsync(stoppingToken));
        }
        catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
        {
            // Shutting down.
        }
    }

    [LoggerMessage(EventId = 6004, EventName = "jobs.daily.failed", Level = LogLevel.Error,
        Message = "Background job {Job} failed; it will run again at the next interval")]
    private static partial void LogFailed(ILogger logger, Exception exception, string job);
}
