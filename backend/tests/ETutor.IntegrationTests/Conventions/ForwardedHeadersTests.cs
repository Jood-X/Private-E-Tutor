using System.Net;
using ETutor.IntegrationTests.Infrastructure;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace ETutor.IntegrationTests.Conventions;

/// <summary>Every request arrives from <see cref="PeerAddress"/>, as if through a proxy at that address.</summary>
public abstract class ProxiedApiFactory : ApiFactory
{
    public const string TrustedProxy = "10.0.0.1";

    protected abstract string PeerAddress { get; }

    public override Task InitializeAsync() => Task.CompletedTask;

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        base.ConfigureWebHost(builder);
        builder.UseSetting("ForwardedHeaders:Enabled", "true");
        builder.UseSetting("ForwardedHeaders:KnownProxies:0", TrustedProxy);
        builder.ConfigureTestServices(services => services.AddSingleton<IStartupFilter>(new PeerFilter(PeerAddress)));
    }

    private sealed class PeerFilter(string address) : IStartupFilter
    {
        public Action<IApplicationBuilder> Configure(Action<IApplicationBuilder> next) => app =>
        {
            app.Use((context, nextMiddleware) =>
            {
                context.Connection.RemoteIpAddress = IPAddress.Parse(address);
                return nextMiddleware(context);
            });
            next(app);
        };
    }
}

public sealed class TrustedProxyFactory : ProxiedApiFactory
{
    protected override string PeerAddress => TrustedProxy;
}

public sealed class UntrustedPeerFactory : ProxiedApiFactory
{
    protected override string PeerAddress => "198.51.100.9";
}

public sealed class ForwardedHeadersTests(TrustedProxyFactory trusted, UntrustedPeerFactory untrusted)
    : IClassFixture<TrustedProxyFactory>, IClassFixture<UntrustedPeerFactory>
{
    private static async Task<string> ClientIpAsync(ApiFactory factory)
    {
        using var request = new HttpRequestMessage(HttpMethod.Get, "/api/v1/test-only/client-ip");
        request.Headers.Add("X-Forwarded-For", "203.0.113.7");
        var response = await factory.CreateClient().SendAsync(request);
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        return (await response.ReadEnvelopeAsync<string>()).Data!;
    }

    [Fact]
    public async Task ATrustedProxy_SetsTheClientAddress() =>
        Assert.Equal("203.0.113.7", await ClientIpAsync(trusted));

    [Fact]
    public async Task AnyoneElse_CannotChooseTheirAddress() =>
        Assert.Equal("198.51.100.9", await ClientIpAsync(untrusted));
}
