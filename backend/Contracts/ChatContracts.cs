namespace Backend.Contracts;

public record CreateChatRequest(string? Title);

public record RenameChatRequest(string? Title);

public record SendTextMessageRequest(string? Text);

public record ChatDto(
    Guid Id,
    string Title,
    IReadOnlyList<ChatMessageDto> Messages,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt);

public record SendMessageResponse(ChatDto Chat, ChatMessageDto AssistantMessage);

public record ChatMessageDto(
    Guid Id,
    string Role,
    string Text,
    AttachmentDto? Attachment,
    DateTimeOffset CreatedAt);

public record AttachmentDto(
    string Name,
    string Type,
    string? ContentType,
    long Size);
