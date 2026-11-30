# Kdenlive in-memory live-control module

This directory contains the first isolated C++ IPC component for a custom
Kdenlive build. It is deliberately a small library rather than a fake stock
Kdenlive plugin: current Kdenlive does not expose a supported dynamic plugin
point for writing the live `TimelineModel`.

The server uses a Windows-friendly `QLocalServer`/`QLocalSocket` transport and
one JSON request per line. Every request requires the per-instance auth token.
The `Backend` callback is where a Kdenlive fork binds the current document and
`TimelineModel` on the GUI thread. `kdenlive_host_backend.cpp` contains the
first real host adapter for the current Kdenlive source API: it exposes a
timeline snapshot plus move, trim and remove operations through the normal
undo-aware model requests.

Initial protocol methods:

- `capabilities` — transport, protocol version and supported methods;
- backend methods such as `get_timeline`, `insert_clip`, `move_clip`, `trim_clip`,
  `remove_clip`, `add_mix`, and `set_effect` are intentionally delegated to the
  host adapter so they can use Kdenlive's current API safely.

The bridge remains file-backed when this library is not present. The host
integration should start the server after the document/timeline model is
initialized, stop it before shutdown, and generate a random token per process
rather than storing a reusable credential in the project.

On Windows, `bridge/live-plugin-request.ps1` is the named-pipe client used by
the MCP wrapper. The custom host writes a short-lived
`kdenlive-live-control-<pid>.json` descriptor beside its executable; `live.py`
discovers the newest descriptor automatically. The environment variables
`KDENLIVE_MCP_LIVE_PIPE` and `KDENLIVE_MCP_LIVE_TOKEN` remain supported as an
explicit override.

## Build

This component requires Qt 6 Core and Network and is intended to be added to a
Kdenlive source build. It is not loaded by the stock Windows Kdenlive binary.
See `KDENLIVE_INTEGRATION.md` for the host hook, first milestone and build
requirements.
