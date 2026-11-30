#pragma once

#include <QObject>

#include <memory>

class Core;

namespace KdenliveLiveControl {

class Server;

// Owns the IPC server lifecycle inside a Kdenlive process. Construct and start
// this object on Kdenlive's GUI thread after the initial document is available.
class HostBridge final : public QObject {
    Q_OBJECT

public:
    explicit HostBridge(Core *core, QObject *parent = nullptr);
    ~HostBridge() override;

    bool start(QString *error = nullptr);
    void stop();
    bool isRunning() const;
    QString pipeName() const { return m_pipeName; }
    QString authToken() const { return m_authToken; }

private:
    Core *m_core;
    QString m_pipeName;
    QString m_authToken;
    QString m_endpointPath;
    std::unique_ptr<Server> m_server;
};

} // namespace KdenliveLiveControl
