using Backend.Models;

namespace Backend.Services;

public interface IChatAgent
{
    ValueTask<string> GetResponseAsync(ChatAgentRequest request, CancellationToken cancellationToken);
}

public sealed record ChatAgentRequest(
    Guid ChatId,
    string UserText,
    AttachmentState? Attachment);

public sealed class DemoChatAgent : IChatAgent
{
    public ValueTask<string> GetResponseAsync(
        ChatAgentRequest request,
        CancellationToken cancellationToken)
    {
        var response = request.Attachment is null
            ? BuildTextResponse(request.UserText)
            : BuildAttachmentResponse(request.Attachment);

        return ValueTask.FromResult(response);
    }

    private static string BuildTextResponse(string text)
    {
        return $"API response: \"{text}\"";
    }

    private static string BuildAttachmentResponse(AttachmentState attachment)
    {
        return attachment.Type switch
        {
            "photo" => $"API response: I received your photo \"{attachment.Name}\".",
            "voice" => $"API response: I received your voice message \"{attachment.Name}\".",
            _ => $"API response: I received your file \"{attachment.Name}\".",
        };
    }
}
