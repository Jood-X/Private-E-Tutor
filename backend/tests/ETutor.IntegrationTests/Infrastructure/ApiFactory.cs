using ETutor.Application.Abstractions;
using ETutor.Infrastructure.Persistence;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;

namespace ETutor.IntegrationTests.Infrastructure;

/// <summary>
/// Hosts the real API against a real SQL Server database (LocalDB by default). The database is
/// dropped and rebuilt from the migrations once per test run, which also proves the migrations
/// are reproducible. Override the connection with the ETUTOR_TEST_DB environment variable.
/// </summary>
public class ApiFactory : WebApplicationFactory<Program>, IAsyncLifetime
{
    public const string TestEnvironment = "Testing";

    private const string DefaultConnectionString =
        @"Server=(localdb)\MSSQLLocalDB;Database=ETutor_IntegrationTests;Trusted_Connection=True;TrustServerCertificate=True";

    /// <summary>Test-only key (never used outside the test host).</summary>
    public const string TestSigningKey = "integration-tests-signing-key-0123456789-abcdef";

    /// <summary>The load test (ETUTOR_LOAD=1) sends tens of thousands of requests from one address.</summary>
    private static bool LoadRun => Environment.GetEnvironmentVariable("ETUTOR_LOAD") == "1";

    protected virtual int RateLimitPermits => LoadRun ? 100_000 : 10_000;

    protected virtual int AuthRateLimitPermits => 10_000;

    public virtual async Task InitializeAsync()
    {
        using var scope = Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        await db.Database.EnsureDeletedAsync();
        await db.Database.MigrateAsync();
    }

    Task IAsyncLifetime.DisposeAsync() => DisposeAsync().AsTask();

    /// <summary>Answers video lookups for every test in the collection (see <see cref="FakeVideoProvider"/>).</summary>
    public FakeVideoProvider Videos { get; } = new();

    /// <summary>Every email the API sends during the test run.</summary>
    public CapturingEmailSender Emails { get; } = new();

    /// <summary>SQL commands sent by the API (query budgets, Phase 7b.3).</summary>
    public SqlCommandCounter Sql { get; } = new();

    /// <summary>Appended to the test database's name, so hosts with different settings can run side by side.</summary>
    protected virtual string DatabaseSuffix => string.Empty;

    /// <summary>Extra settings for a specialised test host (applied after the defaults).</summary>
    protected virtual void ConfigureSettings(IWebHostBuilder builder)
    {
    }

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment(TestEnvironment);
        var database = new SqlConnectionStringBuilder(Environment.GetEnvironmentVariable("ETUTOR_TEST_DB") ?? DefaultConnectionString);
        database.InitialCatalog += DatabaseSuffix;
        builder.UseSetting("ConnectionStrings:Database", database.ConnectionString);
        builder.UseSetting("RateLimiting:PermitLimit", RateLimitPermits.ToString(System.Globalization.CultureInfo.InvariantCulture));
        builder.UseSetting("RateLimiting:WindowSeconds", LoadRun ? "3600" : "60");
        builder.UseSetting("RateLimiting:AuthPermitLimit", AuthRateLimitPermits.ToString(System.Globalization.CultureInfo.InvariantCulture));
        builder.UseSetting("Jwt:SigningKey", TestSigningKey);
        builder.UseSetting("FileStorage:RootPath", Path.Combine(Path.GetTempPath(), "etutor-integration-tests", "files"));
        builder.UseSetting("Serilog:MinimumLevel:Default", "Warning");
        builder.UseSetting("FileCleanup:Enabled", "false"); // tests run the cleanup directly
        builder.UseSetting("VideoRecheck:Enabled", "false"); // and the video re-check
        ConfigureSettings(builder);
        builder.ConfigureTestServices(services =>
        {
            services.AddControllers().AddApplicationPart(typeof(TestOnlyController).Assembly);

            // Never call YouTube from tests.
            services.RemoveAll<IVideoProvider>();
            services.AddSingleton<IVideoProvider>(Videos);

            services.RemoveAll<IEmailSender>();
            services.AddSingleton<IEmailSender>(Emails);

            services.ConfigureDbContext<AppDbContext>(options => options.AddInterceptors(Sql));
        });
    }
}

[CollectionDefinition(Name)]
public sealed class ApiTestGroup : ICollectionFixture<ApiFactory>
{
    public const string Name = "api";
}
