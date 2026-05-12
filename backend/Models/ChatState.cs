namespace Backend.Models;

public class ChatState
{
    public required Guid Id { get; init; }
    public required string Title { get; set; }
    public List<ChatMessageState> Messages { get; } = [];
    public required DateTimeOffset CreatedAt { get; init; }
    public required DateTimeOffset UpdatedAt { get; set; }
}

public class ChatMessageState
{
    public required Guid Id { get; init; }
    public required string Role { get; init; }
    public required string Text { get; init; }
    public AttachmentState? Attachment { get; init; }
    public required DateTimeOffset CreatedAt { get; init; }
}

public class AttachmentState
{
    public required string Name { get; init; }
    public required string Type { get; init; }
    public string? ContentType { get; init; }
    public required long Size { get; init; }
}
