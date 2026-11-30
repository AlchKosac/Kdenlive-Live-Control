#pragma once

#include "live_control_server.h"

class Core;

namespace KdenliveLiveControl {

// Adapter for an in-process Kdenlive build. The server must be created on the
// GUI thread; requests are then dispatched on that same thread and therefore
// use Kdenlive's normal undo-aware TimelineModel entry points.
Backend makeKdenliveBackend(Core *core);

} // namespace KdenliveLiveControl
