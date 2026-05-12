using Backend.Monitoring;

namespace Backend.Endpoints;

public static class MonitorEndpoints
{
    public static IEndpointRouteBuilder MapMonitorEndpoints(this IEndpointRouteBuilder endpoints)
    {
        endpoints.MapGet("/", () => Results.Redirect("/api-monitor"));
        endpoints.MapGet("/api-monitor", () => Results.Content(ApiMonitorPage.Html, "text/html"));
        endpoints.MapGet("/api/requests", (ApiRequestLog requestLog) =>
        {
            return Results.Ok(requestLog.GetRecent());
        });

        return endpoints;
    }
}
