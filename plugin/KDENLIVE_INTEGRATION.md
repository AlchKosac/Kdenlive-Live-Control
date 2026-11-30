# Integrating the module into a Kdenlive build

The IPC server is independent of Kdenlive private headers. The optional host
adapter is compiled against the Kdenlive source tree and is intentionally kept
separate, so the stock/file-backed fallback remains buildable when internals
move.

## Host integration

1. Add `plugin/` to the Kdenlive build and link `kdenlive_live_control` with
   Qt 6 Core and Network.
2. Compile the optional host target and construct
   `KdenliveLiveControl::HostBridge(pCore, this)` after the document is ready.
   Call `start()` once and keep the bridge alive for the Kdenlive process.
3. `HostBridge` generates a random token per process and a unique pipe name
   containing the Kdenlive PID. It writes a short-lived endpoint descriptor
   beside the executable for local discovery; do not store the token in the
   project. Explicit pipe/token environment variables still override discovery.
4. The adapter binds `Core::currentDoc()`, `currentTimelineId()` and
   `KdenliveDoc::getTimeline()` for each request, so it does not retain a stale
   model pointer across document switches. Mutations use Kdenlive's existing
   undoable `TimelineModel` requests.
5. Call `stop()` before the document is closed.

Minimal host hook:

```cpp
m_liveBridge = std::make_unique<KdenliveLiveControl::HostBridge>(pCore, this);
QString error;
if (!m_liveBridge->start(&error)) {
    qWarning() << "Live control unavailable:" << error;
}
```

The server is not a dynamic plugin API for the stock binary. It is a small
in-process component for a maintained Kdenlive fork, which is the safe way to
reach the private timeline model without simulating UI input.

## Implemented first milestone

The host adapter implements `capabilities`, `get_timeline`, `insert_clip`,
`move_clip`, `trim_clip` and `remove_clip`. Mutations require the revision returned by
`get_timeline` and return a new revision after a successful undoable operation.
Mix and effect operations remain delegated/unsupported until their host-side
argument mapping is finalized.

## Build environment

The current Windows workstation has Kdenlive binaries and Visual Studio, but no
Qt development headers, Qt CMake package, or Ninja. Building the host fork
therefore requires a Kdenlive/Craft or Qt development environment in addition
to this repository.

The optional host target also needs the same MLT headers, generated Kdenlive
configuration headers and dependency include paths as the Kdenlive build. A
bare source checkout is not sufficient; pass its source path to CMake from the
Kdenlive build configuration with `-DKDENLIVE_SOURCE_DIR=...`.

For the isolated module, use:

```powershell
.\plugin\bootstrap-qt.ps1
.\plugin\build.ps1
```

The bootstrap stores Qt on `D:` and the build uses the installed Visual Studio
generator; no compiler or SDK files are written into the Git repository.

The isolated module was verified on this workstation with Qt 6.8.3 and MSVC
19.44; the Release build produced `kdenlive_live_control.lib`.
