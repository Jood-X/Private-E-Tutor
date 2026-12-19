using System.Net.Http.Json;
using ETutor.Application.Users;
using ETutor.Infrastructure.Persistence;
using ETutor.IntegrationTests.Infrastructure;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;

namespace ETutor.IntegrationTests.Users;

/// <summary>D43: sessions in a web browser last 7 days instead of 30 (weaker storage than the phone's keystore).</summary>
[Collection(ApiTestGroup.Name)]
public sealed class BrowserSessionTests(ApiFactory factory)
{
    [Fact]
    public async Task BrowserSignIns_GetAShorterRefreshToken_ThanTheApp()
    {
        var registered = await factory.CreateClient().RegisterStudentAsync();
        var request = new LoginRequest(registered.User.Email, AuthClient.Password);

        var phone = await factory.CreateClient().PostAsJsonAsync("/api/v1/auth/login", request);
        var browserClient = factory.CreateClient();
        browserClient.DefaultRequestHeaders.Add("X-Client-Platform", "web");
        var browser = await browserClient.PostAsJsonAsync("/api/v1/auth/login", request);
        phone.EnsureSuccessStatusCode();
        browser.EnsureSuccessStatusCode();

        using var scope = factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        var tokens = await db.RefreshTokens.Where(token => token.UserId == registered.User.Id)
            .OrderByDescending(token => token.CreatedAtUtc)
            .Select(token => new { token.CreatedAtUtc, token.ExpiresAtUtc })
            .Take(2)
            .ToListAsync();
        var lifetimes = tokens.ConvertAll(token => token.ExpiresAtUtc - token.CreatedAtUtc);

        Assert.Equal(2, lifetimes.Count);
        Assert.Contains(lifetimes, lifetime => Math.Abs(lifetime.TotalDays - 7) < 0.01);
        Assert.Contains(lifetimes, lifetime => Math.Abs(lifetime.TotalDays - 30) < 0.01);
    }
}
