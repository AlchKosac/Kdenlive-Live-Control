#pragma once

#include <QJsonObject>
#include <QLocalServer>

#include <functional>

namespace KdenliveLiveControl {

using Backend = std::function<QJsonObject(const QString &method, const QJsonObject &params)>;

class Server final : public QObject {
    Q_OBJECT

public:
    explicit Server(QString socketName, QString authToken, Backend backend, QObject *parent = nullptr);
    bool start(QString *error = nullptr);
    void stop();
    bool isListening() const { return m_server.isListening(); }
    QString socketName() const { return m_socketName; }

private:
    void acceptConnection();
    void readClient();
    void handleLine(class QLocalSocket *socket, const QByteArray &line);
    QJsonObject dispatch(const QJsonObject &request) const;

    QString m_socketName;
    QString m_authToken;
    Backend m_backend;
    QLocalServer m_server;
};

} // namespace KdenliveLiveControl
