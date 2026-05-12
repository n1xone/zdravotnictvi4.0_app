namespace Backend.Monitoring;

public record ApiRequestEntry(
    long Id,
    DateTimeOffset StartedAt,
    string Method,
    string Path,
    string QueryString,
    int StatusCode,
    long ElapsedMilliseconds,
    string? RequestContentType,
    long? RequestContentLength,
    string? RemoteIpAddress);
