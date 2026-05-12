using Backend.Contracts;
using Backend.Models;
using Backend.Services;

namespace Backend.Endpoints;

public static class ChatEndpoints
{
    private const long MaxAttachmentBytes = 25 * 1024 * 1024;

    public static IEndpointRouteBuilder MapChatEndpoints(this IEndpointRouteBuilder endpoints)
    {
        var chatApi = endpoints.MapGroup("/api/chats");

        chatApi.MapGet("/", (ChatStore store) =>
        {
            return Results.Ok(store.GetChats());
        });

        chatApi.MapPost("/", (ChatStore store, CreateChatRequest request) =>
        {
            var chat = store.CreateChat(request.Title);
            return Results.Created($"/api/chats/{chat.Id}", chat);
        });

        chatApi.MapDelete("/{chatId:guid}", (Guid chatId, ChatStore store) =>
        {
            return store.DeleteChat(chatId) ? Results.NoContent() : Results.NotFound();
        });

        chatApi.MapPatch("/{chatId:guid}/title", (
            Guid chatId,
            ChatStore store,
            RenameChatRequest request) =>
        {
            var chat = store.RenameChat(chatId, request.Title);
            return chat is null ? Results.NotFound() : Results.Ok(chat);
        });

        chatApi.MapPost("/{chatId:guid}/messages/text", async (
            Guid chatId,
            ChatStore store,
            SendTextMessageRequest request,
            IChatAgent agent,
            CancellationToken cancellationToken) =>
        {
            if (string.IsNullOrWhiteSpace(request.Text))
            {
                return Results.BadRequest(new { error = "Message text cannot be empty." });
            }

            if (!store.ChatExists(chatId))
            {
                return Results.NotFound();
            }

            return await SendTextMessageAsync(chatId, store, request, agent, cancellationToken);
        });

        chatApi.MapPost("/{chatId:guid}/messages", async (
            Guid chatId,
            HttpRequest request,
            ChatStore store,
            IChatAgent agent,
            CancellationToken cancellationToken) =>
        {
            if (!store.ChatExists(chatId))
            {
                return Results.NotFound();
            }

            if (!request.HasFormContentType)
            {
                return Results.BadRequest(new { error = "Expected multipart/form-data." });
            }

            var form = await request.ReadFormAsync(cancellationToken);
            var attachment = form.Files.GetFile("attachment");
            var text = form["text"].ToString();

            if (string.IsNullOrWhiteSpace(text) && attachment is null)
            {
                return Results.BadRequest(new { error = "Message text or attachment is required." });
            }

            if (attachment is { Length: <= 0 })
            {
                return Results.BadRequest(new { error = "Attachment cannot be empty." });
            }

            if (attachment is { Length: > MaxAttachmentBytes })
            {
                return Results.BadRequest(new { error = "Attachment is larger than 25 MB." });
            }

            var attachmentType = form["attachmentType"].ToString();
            var agentAttachment = attachment is null
                ? null
                : new AttachmentState
                {
                    Name = attachment.FileName,
                    Type = attachmentType,
                    ContentType = attachment.ContentType,
                    Size = attachment.Length,
                };

            var assistantText = await agent.GetResponseAsync(
                new ChatAgentRequest(chatId, text.Trim(), agentAttachment),
                cancellationToken);

            var result = store.AddUserMessage(
                chatId,
                text,
                attachmentType,
                attachment?.FileName,
                attachment?.ContentType,
                attachment?.Length,
                assistantText);

            return result is null ? Results.NotFound() : Results.Ok(result);
        });

        return endpoints;
    }

    private static async Task<IResult> SendTextMessageAsync(
            Guid chatId,
            ChatStore store,
            SendTextMessageRequest request,
            IChatAgent agent,
            CancellationToken cancellationToken)
    {
        var text = request.Text?.Trim() ?? string.Empty;
        var assistantText = await agent.GetResponseAsync(
            new ChatAgentRequest(chatId, text, null),
            cancellationToken);

        var result = store.AddUserMessage(
            chatId,
            text,
            string.Empty,
            null,
            null,
            null,
            assistantText);

        return result is null ? Results.NotFound() : Results.Ok(result);
    }
}
