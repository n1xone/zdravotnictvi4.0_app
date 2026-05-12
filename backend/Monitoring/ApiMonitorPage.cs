namespace Backend.Monitoring;

public static class ApiMonitorPage
{
    public const string Html = """
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>NIS API Monitor</title>
  <style>
    :root {
      font-family: Inter, system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
      background: #f8fafc;
      color: #0f172a;
    }

    body {
      margin: 0;
    }

    header {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 16px;
      padding: 20px 28px;
      background: #0f172a;
      color: white;
    }

    h1 {
      margin: 0;
      font-size: 22px;
    }

    main {
      padding: 24px 28px;
    }

    .toolbar {
      position: sticky;
      top: 0;
      z-index: 10;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      margin: -24px -28px 18px;
      padding: 18px 28px;
      background: #f8fafc;
      border-bottom: 1px solid #e2e8f0;
    }

    .status {
      color: #475569;
      font-size: 14px;
    }

    .actions {
      display: flex;
      align-items: center;
      gap: 10px;
    }

    .updated-at {
      color: #64748b;
      font-size: 13px;
      white-space: nowrap;
    }

    button {
      border: 1px solid #cbd5e1;
      background: white;
      color: #0f172a;
      border-radius: 8px;
      min-height: 44px;
      padding: 0 16px;
      font: inherit;
      font-weight: 700;
      cursor: pointer;
      pointer-events: auto;
      user-select: none;
    }

    button:hover {
      border-color: #64748b;
      background: #f1f5f9;
    }

    button:active {
      transform: translateY(1px);
    }

    button:disabled {
      cursor: wait;
      opacity: .65;
      transform: none;
    }

    table {
      width: 100%;
      border-collapse: collapse;
      background: white;
      border: 1px solid #e2e8f0;
      border-radius: 8px;
      overflow: hidden;
    }

    th, td {
      padding: 12px 14px;
      border-bottom: 1px solid #e2e8f0;
      text-align: left;
      vertical-align: top;
      font-size: 14px;
    }

    th {
      background: #f1f5f9;
      color: #334155;
      font-size: 12px;
      text-transform: uppercase;
    }

    tr:last-child td {
      border-bottom: 0;
    }

    code {
      font-family: "JetBrains Mono", "SFMono-Regular", Consolas, monospace;
      font-size: 13px;
    }

    .method {
      display: inline-block;
      min-width: 54px;
      border-radius: 6px;
      padding: 3px 8px;
      background: #dbeafe;
      color: #1d4ed8;
      font-weight: 800;
      text-align: center;
    }

    .ok {
      color: #047857;
      font-weight: 800;
    }

    .bad {
      color: #b91c1c;
      font-weight: 800;
    }

    .empty {
      padding: 32px;
      text-align: center;
      color: #64748b;
      background: white;
      border: 1px solid #e2e8f0;
      border-radius: 8px;
    }
  </style>
</head>
<body>
  <header>
    <h1>NIS API Monitor</h1>
    <div>OpenAPI JSON: <code>/openapi/v1.json</code></div>
  </header>
  <main>
    <div class="toolbar">
      <div class="status" id="status">Loading requests...</div>
      <div class="actions">
        <div class="updated-at" id="updatedAt">Not updated yet</div>
        <button type="button" id="refresh">Refresh</button>
      </div>
    </div>
    <div id="content" class="empty">No requests yet.</div>
  </main>
  <script>
    const statusEl = document.getElementById('status');
    const contentEl = document.getElementById('content');
    const refreshButton = document.getElementById('refresh');
    const updatedAtEl = document.getElementById('updatedAt');
    let isLoading = false;

    function escapeHtml(value) {
      return String(value ?? '')
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#039;');
    }

    function render(entries) {
      statusEl.textContent = `${entries.length} recent request${entries.length === 1 ? '' : 's'} - auto-refresh every 2s`;

      if (entries.length === 0) {
        contentEl.className = 'empty';
        contentEl.textContent = 'No requests yet. Use the Flutter app or call /api/chats.';
        return;
      }

      contentEl.className = '';
      contentEl.innerHTML = `
        <table>
          <thead>
            <tr>
              <th>ID</th>
              <th>Time</th>
              <th>Method</th>
              <th>Path</th>
              <th>Status</th>
              <th>Duration</th>
              <th>Request</th>
              <th>Remote</th>
            </tr>
          </thead>
          <tbody>
            ${entries.map(entry => `
              <tr>
                <td><code>#${entry.id}</code></td>
                <td>${new Date(entry.startedAt).toLocaleTimeString()}</td>
                <td><span class="method">${escapeHtml(entry.method)}</span></td>
                <td><code>${escapeHtml(entry.path)}${escapeHtml(entry.queryString)}</code></td>
                <td class="${entry.statusCode < 400 ? 'ok' : 'bad'}">${entry.statusCode}</td>
                <td>${entry.elapsedMilliseconds} ms</td>
                <td>
                  ${entry.requestContentType ? escapeHtml(entry.requestContentType) : '-'}
                  ${entry.requestContentLength ? `<br><code>${entry.requestContentLength} bytes</code>` : ''}
                </td>
                <td>${escapeHtml(entry.remoteIpAddress ?? '-')}</td>
              </tr>
            `).join('')}
          </tbody>
        </table>`;
    }

    async function loadRequests() {
      if (isLoading) return;
      isLoading = true;
      refreshButton.disabled = true;
      refreshButton.textContent = 'Refreshing...';

      try {
        const response = await fetch('/api/requests', { cache: 'no-store' });
        if (!response.ok) throw new Error(`HTTP ${response.status}`);
        render(await response.json());
        updatedAtEl.textContent = `Updated ${new Date().toLocaleTimeString()}`;
      } catch (error) {
        statusEl.textContent = `Could not load requests: ${error.message}`;
      } finally {
        isLoading = false;
        refreshButton.disabled = false;
        refreshButton.textContent = 'Refresh';
      }
    }

    refreshButton.addEventListener('click', event => {
      event.preventDefault();
      loadRequests();
    });
    loadRequests();
    setInterval(loadRequests, 2000);
  </script>
</body>
</html>
""";
}
