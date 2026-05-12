## Run

Terminal 1: start backend.

```bash
cd /zdravotnictvi4_app/backend
dotnet run --launch-profile http
```

Open API monitor in browser:

```text
http://localhost:5184/api-monitor
```

Terminal 2: start Flutter app.

```bash
cd /zdravotnictvi4_app/frontend
flutter pub get
flutter run -d linux
```

Use the app and watch requests appear in `api-monitor`.

If the backend is not running on `http://localhost:5184`, pass the API address
at build/run time:

```bash
flutter run -d linux --dart-define=API_BASE_URL=http://127.0.0.1:5184
```

For Android emulator use the host-machine alias:

```bash
flutter run -d android --dart-define=API_BASE_URL=http://10.0.2.2:5184
```

## C# text requests

Text-only messages can be sent as JSON, which is the easiest path for a future
C# AI agent client.

```http
POST http://localhost:5184/api/chats/{chatId}/messages/text
Content-Type: application/json

{
  "text": "Hello agent"
}
```

The backend uses `System.Text.Json` source-generated serialization in
`backend/Contracts/ChatJsonSerializerContext.cs` for the chat DTOs and request
contracts.

## Connecting a real AI agent

The demo response is isolated behind `IChatAgent` in
`backend/Services/ChatAgent.cs`. To connect a real agent, create another
implementation of `IChatAgent` and replace this registration in
`backend/Program.cs`:

```csharp
builder.Services.AddSingleton<IChatAgent, DemoChatAgent>();
```

The API endpoints and chat history store do not need to change. Text, file,
photo and voice metadata are already passed to the agent request.

Minimal C# client example:

```csharp
using System.Net.Http.Json;

var http = new HttpClient { BaseAddress = new Uri("http://localhost:5184") };
var chat = await http.PostAsJsonAsync("/api/chats/", new { title = "Agent chat" });
var createdChat = await chat.Content.ReadFromJsonAsync<ChatDto>();

await http.PostAsJsonAsync(
    $"/api/chats/{createdChat!.Id}/messages/text",
    new { text = "Text for the AI agent" });
```

## Check

Backend:

```bash
cd /zdravotnictvi4_app/backend
dotnet build
```

Frontend:

```bash
cd /zdravotnictvi4_app/frontend
flutter analyze
flutter test
```

## Notes

- Backend URL: `http://localhost:5184`
- API monitor: `http://localhost:5184/api-monitor`
- Chat history is stored in backend memory for now, so it resets after backend restart.
