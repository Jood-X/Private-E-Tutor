using ETutor.Api.Security;
using ETutor.IntegrationTests.Infrastructure;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Routing;
using Microsoft.Extensions.DependencyInjection;

namespace ETutor.IntegrationTests.Conventions;

/// <summary>
/// Inventory of every endpoint's access rule (Phase 7b.1): a new endpoint fails this test until someone decides
/// whether it is public, for any signed-in user, or for one role.
/// </summary>
[Collection(ApiTestGroup.Name)]
public sealed class EndpointAuthorizationTests(ApiFactory factory)
{
    /// <summary>Endpoints anyone may call (credential and catalog endpoints, the guardian page, health).</summary>
    private static readonly string[] PublicPrefixes = ["api/v1/auth/", "api/v1/catalog/", "api/v1/app-config", "consent/", "health", "api/v1/test-only/", "openapi/"];

    /// <summary>Endpoints any signed-in user may call: their own account, and resources (checked per item).</summary>
    private static readonly string[] AnyUserPrefixes = ["api/v1/me", "api/v1/resources/"];

    [Fact]
    public void EveryEndpoint_IsPublicOnPurpose_OrNeedsSignIn_AndRoleAreasNeedTheirRole()
    {
        _ = factory.CreateClient();
        var endpoints = factory.Services.GetRequiredService<EndpointDataSource>().Endpoints.OfType<RouteEndpoint>().ToList();
        Assert.NotEmpty(endpoints);

        var problems = new List<string>();
        foreach (var endpoint in endpoints)
        {
            var route = (endpoint.RoutePattern.RawText ?? string.Empty).TrimStart('/');
            var isPublic = endpoint.Metadata.GetMetadata<IAllowAnonymous>() is not null;
            var policies = endpoint.Metadata.GetOrderedMetadata<IAuthorizeData>()
                .Select(data => data.Policy).OfType<string>().ToHashSet(StringComparer.Ordinal);

            if (isPublic != PublicPrefixes.Any(prefix => route.StartsWith(prefix, StringComparison.Ordinal)))
            {
                problems.Add($"{route}: public={isPublic}, but the public list says otherwise");
                continue;
            }

            if (isPublic)
            {
                continue;
            }

            if (route.StartsWith("api/v1/teacher/", StringComparison.Ordinal) && !policies.Contains(Policies.Teacher))
            {
                problems.Add($"{route}: teacher area without the teacher policy");
            }
            else if (route.StartsWith("api/v1/learning/", StringComparison.Ordinal) && !policies.Contains(Policies.Student))
            {
                problems.Add($"{route}: student area without the student policy");
            }
            else if (policies.Count == 0 && !AnyUserPrefixes.Any(prefix => route.StartsWith(prefix, StringComparison.Ordinal)))
            {
                problems.Add($"{route}: any signed-in user can call it; give it a role policy or list it");
            }
        }

        Assert.True(problems.Count == 0, string.Join(Environment.NewLine, problems));
    }
}
