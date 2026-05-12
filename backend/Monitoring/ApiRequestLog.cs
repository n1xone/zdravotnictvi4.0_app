namespace Backend.Monitoring;

public class ApiRequestLog
{
    private const int MaxEntries = 250;
    private readonly object _sync = new();
    private readonly Queue<ApiRequestEntry> _entries = new();
    private long _nextId;

    public void Add(ApiRequestEntry entry)
    {
        lock (_sync)
        {
            _entries.Enqueue(entry);

            while (_entries.Count > MaxEntries)
            {
                _entries.Dequeue();
            }
        }
    }

    public long NextId()
    {
        return Interlocked.Increment(ref _nextId);
    }

    public IReadOnlyList<ApiRequestEntry> GetRecent()
    {
        lock (_sync)
        {
            return _entries.Reverse().ToArray();
        }
    }
}
