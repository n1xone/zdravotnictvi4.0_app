using System.Diagnostics;

namespace Backend.Monitoring;

public static class ApiRequestLoggingExtensions
{
    public static IApplicationBuilder UseApiRequestLogging(this IApplicationBuilder app)
    {
        return app.Use(async (context, next) =>
        {
            var path = context.Request.Path.Value ?? "";

            if (ShouldSkipLogging(path))
            {
                await next();
                return;
            }

            var requestLog = context.RequestServices.GetRequiredService<ApiRequestLog>();
            var startedAt = DateTimeOffset.Now;
            var stopwatch = Stopwatch.StartNew();

            try
            {
                await next();
            }
            finally
            {
                stopwatch.Stop();

                var entry = BuildEntry(context, requestLog.NextId(), startedAt, stopwatch);
                requestLog.Add(entry);
                WriteConsoleLog(entry);
            }
        });
    }

    private static bool ShouldSkipLogging(string path)
    {
        return path.Equals("/api-monitor", StringComparison.OrdinalIgnoreCase) ||
            path.Equals("/api/requests", StringComparison.OrdinalIgnoreCase);
    }

    private static ApiRequestEntry BuildEntry(
        HttpContext context,
        long id,
        DateTimeOffset startedAt,
        Stopwatch stopwatch)
    {
        return new ApiRequestEntry(
            id,
            startedAt,
            context.Request.Method,
            context.Request.Path.Value ?? "",
            context.Request.QueryString.Value ?? "",
            context.Response.StatusCode,
            stopwatch.ElapsedMilliseconds,
            context.Request.ContentType,
            context.Request.ContentLength,
            context.Connection.RemoteIpAddress?.ToString());
    }

    private static void WriteConsoleLog(ApiRequestEntry entry)
    {
        Console.WriteLine(
            $"API #{entry.Id} {entry.Method} {entry.Path}{entry.QueryString} -> " +
            $"{entry.StatusCode} in {entry.ElapsedMilliseconds}ms");
    }
}
