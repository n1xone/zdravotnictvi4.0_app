using Backend.Contracts;
using Backend.Endpoints;
using Backend.Monitoring;
using Backend.Services;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddCors(options =>
{
    options.AddPolicy(
        "Frontend",
        policy => policy
            .AllowAnyHeader()
            .AllowAnyMethod()
            .AllowAnyOrigin());
});
builder.Services.AddOpenApi();
builder.Services.ConfigureHttpJsonOptions(options =>
{
    options.SerializerOptions.TypeInfoResolverChain.Insert(0, ChatJsonSerializerContext.Default);
});
builder.Services.AddSingleton<ChatStore>();
builder.Services.AddSingleton<IChatAgent, DemoChatAgent>();
builder.Services.AddSingleton<ApiRequestLog>();

var app = builder.Build();

if (app.Environment.IsDevelopment())
{
    app.MapOpenApi();
}

app.UseCors("Frontend");
app.UseApiRequestLogging();

app.MapMonitorEndpoints();
app.MapChatEndpoints();

app.Run();
