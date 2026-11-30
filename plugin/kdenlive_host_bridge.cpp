#include "kdenlive_host_bridge.h"

#include "kdenlive_host_backend.h"
#include "live_control_server.h"

#include <QCoreApplication>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QDir>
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
        m_endpointPath = QDir(QCoreApplication::applicationDirPath()).filePath(QStringLiteral("kdenlive-live-control-%1.json").arg(pid));
        QFile endpoint(m_endpointPath);
        if (endpoint.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            const QJsonObject payload{{QStringLiteral("pid"), static_cast<qint64>(pid)},
                                       {QStringLiteral("pipe"), m_pipeName},
                                       {QStringLiteral("token"), m_authToken},
                                       {QStringLiteral("protocol"), QStringLiteral("json-lines-v1")}};
            endpoint.write(QJsonDocument(payload).toJson(QJsonDocument::Compact));
            endpoint.close();
        }
        return true;
    }
    m_server.reset();
    m_pipeName.clear();
    m_authToken.clear();
    m_endpointPath.clear();
    return false;
}

void HostBridge::stop()
{
    if (m_server) {
        m_server->stop();
        m_server.reset();
    }
    if (!m_endpointPath.isEmpty()) {
        QFile::remove(m_endpointPath);
    }
    m_pipeName.clear();
    m_authToken.clear();
    m_endpointPath.clear();
}

bool HostBridge::isRunning() const
{
    return m_server && m_server->isListening();
}

} // namespace KdenliveLiveControl
