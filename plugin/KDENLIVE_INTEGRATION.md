# Integrating the module into a Kdenlive build

The repository module is intentionally independent of Kdenlive private headers.
It can therefore be compiled as part of a Kdenlive fork without changing the
wire protocol when Kdenlive internals move.

## Host integration

1. Add `plugin/` to the Kdenlive build and link `kdenlive_live_control` with
   Qt 6 Core and Network.
2. Create one `KdenliveLiveControl::Server` after the current document and its
   `TimelineModel` are initialized. Generate a random token for that process
   and a unique pipe name containing the Kdenlive PID.
3. Implement the `Backend` callback on the Kdenlive GUI thread. Dispatch only
   the allow-listed methods from `live_control_server.cpp`.
4. Use Kdenlive's existing undoable `TimelineModel` requests for mutations:
   insertion, move, resize, deletion, track insertion, timewarp and mix-side
   resize. Return the resulting clip ids and a fresh timeline revision.
5. Stop the server before the document is closed. Never keep a raw model pointer
   after a document switch.

The server is not a dynamic plugin API for the stock binary. It is a small
in-process component for a maintained Kdenlive fork, which is the safe way to
reach the private timeline model without simulating UI input.

## Minimum first milestone

Implement only `capabilities` and `get_timeline` first. Then add one mutation
(`move_clip`) with undo/redo and revision checking. Once that round trip works,
the existing `invoke_live_plugin` MCP tool can exercise the in-memory timeline;
all other mutations can be added behind the same protocol.

## Build environment

The current Windows workstation has Kdenlive binaries and Visual Studio, but no
Qt development headers, Qt CMake package, or Ninja. Building the host fork
therefore requires a Kdenlive/Craft or Qt development environment in addition
to this repository.

For the isolated module, use:

```powershell
.\plugin\bootstrap-qt.ps1
.\plugin\build.ps1
```

The bootstrap stores Qt on `D:` and the build uses the installed Visual Studio
generator; no compiler or SDK files are written into the Git repository.

The isolated module was verified on this workstation with Qt 6.8.3 and MSVC
19.44; the Release build produced `kdenlive_live_control.lib`.
