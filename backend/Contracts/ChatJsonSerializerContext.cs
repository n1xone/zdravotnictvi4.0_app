using System.Text.Json.Serialization;

namespace Backend.Contracts;

[JsonSerializable(typeof(CreateChatRequest))]
[JsonSerializable(typeof(RenameChatRequest))]
[JsonSerializable(typeof(SendTextMessageRequest))]
[JsonSerializable(typeof(ChatDto))]
[JsonSerializable(typeof(ChatDto[]))]
[JsonSerializable(typeof(SendMessageResponse))]
[JsonSerializable(typeof(ChatMessageDto))]
[JsonSerializable(typeof(AttachmentDto))]
public partial class ChatJsonSerializerContext : JsonSerializerContext;
