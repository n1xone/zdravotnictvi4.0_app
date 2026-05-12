using System.Collections.Concurrent;
using Backend.Contracts;
using Backend.Models;

namespace Backend.Services;

public class ChatStore
{
    private readonly ConcurrentDictionary<Guid, ChatState> _chats = new();

    public IReadOnlyList<ChatDto> GetChats()
    {
        return _chats.Values
            .OrderByDescending(chat => chat.UpdatedAt)
            .Select(ToDto)
            .ToArray();
    }

    public ChatDto CreateChat(string? title)
    {
        var now = DateTimeOffset.UtcNow;
        var chat = new ChatState
        {
            Id = Guid.NewGuid(),
            Title = string.IsNullOrWhiteSpace(title) ? "New chat" : title.Trim(),
            CreatedAt = now,
            UpdatedAt = now,
        };

        _chats[chat.Id] = chat;
        return ToDto(chat);
    }

    public bool DeleteChat(Guid chatId)
    {
        return _chats.TryRemove(chatId, out _);
    }

    public bool ChatExists(Guid chatId)
    {
        return _chats.ContainsKey(chatId);
    }

    public ChatDto? RenameChat(Guid chatId, string? title)
    {
        if (!_chats.TryGetValue(chatId, out var chat))
        {
            return null;
        }

        var normalizedTitle = NormalizeTitle(title);
        if (string.IsNullOrWhiteSpace(normalizedTitle))
        {
            return null;
        }

        lock (chat.Messages)
        {
            chat.Title = normalizedTitle;
            chat.UpdatedAt = DateTimeOffset.UtcNow;
        }

        return ToDto(chat);
    }

    public SendMessageResponse? AddUserMessage(
        Guid chatId,
        string text,
        string attachmentType,
        string? attachmentName,
        string? contentType,
        long? attachmentSize,
        string assistantText)
    {
        if (!_chats.TryGetValue(chatId, out var chat))
        {
            return null;
        }

        var normalizedText = text.Trim();
        if (string.IsNullOrWhiteSpace(normalizedText) && attachmentSize is null)
        {
            return null;
        }

        var attachment = BuildAttachment(
            attachmentType,
            attachmentName,
            contentType,
            attachmentSize);

        var userMessage = new ChatMessageState
        {
            Id = Guid.NewGuid(),
            Role = "user",
            Text = normalizedText,
            Attachment = attachment,
            CreatedAt = DateTimeOffset.UtcNow,
        };

        var assistantMessage = new ChatMessageState
        {
            Id = Guid.NewGuid(),
            Role = "assistant",
            Text = assistantText,
            CreatedAt = DateTimeOffset.UtcNow,
        };

        lock (chat.Messages)
        {
            if (chat.Title == "New chat")
            {
                chat.Title = BuildTitle(normalizedText, attachment?.Name);
            }

            chat.Messages.Add(userMessage);
            chat.Messages.Add(assistantMessage);
            chat.UpdatedAt = assistantMessage.CreatedAt;
        }

        return new SendMessageResponse(ToDto(chat), ToDto(assistantMessage));
    }

    private static AttachmentState? BuildAttachment(
        string attachmentType,
        string? attachmentName,
        string? contentType,
        long? attachmentSize)
    {
        if (attachmentSize is null || string.IsNullOrWhiteSpace(attachmentName))
        {
            return null;
        }

        return new AttachmentState
        {
            Name = attachmentName,
            Type = NormalizeAttachmentType(attachmentType),
            ContentType = contentType,
            Size = attachmentSize.Value,
        };
    }

    private static string NormalizeAttachmentType(string type)
    {
        return type.Trim().ToLowerInvariant() switch
        {
            "photo" => "photo",
            "voice" => "voice",
            _ => "file",
        };
    }

    private static string BuildTitle(string text, string? attachmentName)
    {
        var title = string.IsNullOrWhiteSpace(text) ? attachmentName ?? "New chat" : text;
        return NormalizeTitle(title);
    }

    private static string NormalizeTitle(string? title)
    {
        var normalizedTitle = string.IsNullOrWhiteSpace(title) ? "New chat" : title.Trim();
        return normalizedTitle.Length > 42 ? $"{normalizedTitle[..42]}..." : normalizedTitle;
    }

    private static ChatDto ToDto(ChatState chat)
    {
        lock (chat.Messages)
        {
            return new ChatDto(
                chat.Id,
                chat.Title,
                chat.Messages.Select(ToDto).ToArray(),
                chat.CreatedAt,
                chat.UpdatedAt);
        }
    }

    private static ChatMessageDto ToDto(ChatMessageState message)
    {
        return new ChatMessageDto(
            message.Id,
            message.Role,
            message.Text,
            message.Attachment is null
                ? null
                : new AttachmentDto(
                    message.Attachment.Name,
                    message.Attachment.Type,
                    message.Attachment.ContentType,
                    message.Attachment.Size),
            message.CreatedAt);
    }
}
