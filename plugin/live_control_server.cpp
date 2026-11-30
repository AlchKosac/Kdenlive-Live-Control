#include "live_control_server.h"

#include <QJsonDocument>
#include <QJsonValue>
#include <QLocalSocket>

namespace KdenliveLiveControl {

Server::Server(QString socketName, QString authToken, Backend backend, QObject *parent)
    : QObject(parent)
    , m_socketName(std::move(socketName))
    , m_authToken(std::move(authToken))
    , m_backend(std::move(backend))
{
    connect(&m_server, &QLocalServer::newConnection, this, &Server::acceptConnection);
}

bool Server::start(QString *error)
{
    if (m_server.listen(m_socketName)) {
        return true;
    }
    if (error) {
        *error = m_server.errorString();
    }
    return false;
}

void Server::stop()
{
    m_server.close();
}

void Server::acceptConnection()
{
    while (m_server.hasPendingConnections()) {
        auto *socket = m_server.nextPendingConnection();
        connect(socket, &QLocalSocket::readyRead, this, &Server::readClient);
        connect(socket, &QLocalSocket::disconnected, socket, &QObject::deleteLater);
    }
}

void Server::readClient()
{
    auto *socket = qobject_cast<QLocalSocket *>(sender());
    if (!socket) {
        return;
    }
    while (socket->canReadLine()) {
        handleLine(socket, socket->readLine().trimmed());
    }
}

void Server::handleLine(QLocalSocket *socket, const QByteArray &line)
{
    QJsonParseError parseError;
    const auto document = QJsonDocument::fromJson(line, &parseError);
    QJsonObject response;
    if (parseError.error != QJsonParseError::NoError || !document.isObject()) {
        response = {{"id", QJsonValue()}, {"ok", false}, {"error", "invalid_json"}};
    } else {
        response = dispatch(document.object());
    }
    socket->write(QJsonDocument(response).toJson(QJsonDocument::Compact) + '\n');
    socket->flush();
}

QJsonObject Server::dispatch(const QJsonObject &request) const
{
    const auto id = request.value("id");
    if (!request.value("token").isString() || request.value("token").toString() != m_authToken) {
        return {{"id", id}, {"ok", false}, {"error", "unauthorized"}};
    }
    const auto method = request.value("method");
    if (!method.isString() || !request.value("params").isObject()) {
        return {{"id", id}, {"ok", false}, {"error", "invalid_request"}};
    }
    if (method.toString() == QStringLiteral("capabilities")) {
        return {{"id", id}, {"ok", true}, {"result", QJsonObject{{"transport", "QLocalSocket"}, {"protocol", 1}, {"revision_required", true}}}};
    }
    if (!m_backend) {
        return {{"id", id}, {"ok", false}, {"error", "backend_unavailable"}};
    }
    const auto result = m_backend(method.toString(), request.value("params").toObject());
    if (result.value(QStringLiteral("success")).isBool() && !result.value(QStringLiteral("success")).toBool()) {
        return {{"id", id}, {"ok", false}, {"error", result.value(QStringLiteral("error")).toString()}, {"result", result}};
    }
    return {{"id", id}, {"ok", true}, {"result", result}};
}

} // namespace KdenliveLiveControl
