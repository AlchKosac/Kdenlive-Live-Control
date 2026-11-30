#include "kdenlive_host_bridge.h"

#include "kdenlive_host_backend.h"
#include "live_control_server.h"

#include <QCoreApplication>
#include <QUuid>

namespace KdenliveLiveControl {

HostBridge::HostBridge(Core *core, QObject *parent)
    : QObject(parent)
    , m_core(core)
{
}

HostBridge::~HostBridge()
{
    stop();
}

bool HostBridge::start(QString *error)
{
    if (m_server && m_server->isListening()) {
        return true;
    }
    if (!m_core) {
        if (error) *error = QStringLiteral("core_unavailable");
        return false;
    }

    const auto pid = QCoreApplication::applicationPid();
    m_pipeName = QStringLiteral("kdenlive-live-control-%1-%2")
                     .arg(pid)
                     .arg(QUuid::createUuid().toString(QUuid::WithoutBraces));
    m_authToken = QUuid::createUuid().toString(QUuid::WithoutBraces);
    m_server = std::make_unique<Server>(m_pipeName, m_authToken, makeKdenliveBackend(m_core), this);
    if (m_server->start(error)) {
        return true;
    }
    m_server.reset();
    m_pipeName.clear();
    m_authToken.clear();
    return false;
}

void HostBridge::stop()
{
    if (m_server) {
        m_server->stop();
        m_server.reset();
    }
    m_pipeName.clear();
    m_authToken.clear();
}

bool HostBridge::isRunning() const
{
    return m_server && m_server->isListening();
}

} // namespace KdenliveLiveControl
