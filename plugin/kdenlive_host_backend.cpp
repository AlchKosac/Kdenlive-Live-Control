#include "kdenlive_host_backend.h"

#include <QCryptographicHash>
#include <QJsonArray>
#include <QJsonValue>

#include "core.h"
#include "doc/kdenlivedoc.h"
#include "timeline2/model/timelineitemmodel.hpp"

namespace KdenliveLiveControl {
namespace {

QJsonObject failure(const QString &error)
{
    return {{"success", false}, {"error", error}};
}

std::shared_ptr<TimelineItemModel> activeTimeline(Core *core, QString *error)
{
    if (!core || !core->currentDoc()) {
        if (error) *error = QStringLiteral("no_document");
        return {};
    }
    if (core->currentDoc()->isBusy() || core->currentDoc()->closing) {
        if (error) *error = QStringLiteral("document_busy");
        return {};
    }
    const auto timeline = core->currentDoc()->getTimeline(core->currentTimelineId());
    if (!timeline && error) *error = QStringLiteral("no_active_timeline");
    return timeline;
}

QString revision(Core *core, const std::shared_ptr<TimelineItemModel> &timeline)
{
    QByteArray value;
    if (core && core->currentDoc()) {
        value += core->currentDoc()->url().toString().toUtf8();
        value += core->currentDoc()->isModified() ? "|modified" : "|clean";
    }
    if (timeline) {
        value += '|';
        value += timeline->uuid().toString(QUuid::WithoutBraces).toUtf8();
        value += '|';
        value += QByteArray::number(timeline->duration());
        value += '|';
        value += QByteArray::number(timeline->getClipsCount());
        // TimelineItemModel exposes tracks and their child items through the
        // standard QAbstractItemModel interface. Include the actual item
        // positions and durations so a move/trim changes the revision even
        // when the overall timeline duration does not change.
        const QModelIndex root;
        for (int trackRow = 0; trackRow < timeline->rowCount(root); ++trackRow) {
            const QModelIndex trackIndex = timeline->index(trackRow, 0, root);
            value += '|';
            value += QByteArray::number(trackIndex.internalId());
            for (int itemRow = 0; itemRow < timeline->rowCount(trackIndex); ++itemRow) {
                const QModelIndex itemIndex = timeline->index(itemRow, 0, trackIndex);
                const int itemId = static_cast<int>(itemIndex.internalId());
                value += '|';
                value += QByteArray::number(itemId);
                value += ':';
                value += QByteArray::number(timeline->getItemTrackId(itemId));
                value += ':';
                value += QByteArray::number(timeline->getItemPosition(itemId));
                value += ':';
                value += QByteArray::number(timeline->getItemPlaytime(itemId));
            }
        }
    }
    return QString::fromLatin1(QCryptographicHash::hash(value, QCryptographicHash::Sha256).toHex());
}

bool checkRevision(const QJsonObject &params, const QString &current, QJsonObject *result)
{
    const auto expected = params.value(QStringLiteral("revision"));
    if (!expected.isString() || expected.toString().isEmpty()) {
        *result = failure(QStringLiteral("revision_required"));
        return false;
    }
    if (expected.toString() != current) {
        *result = failure(QStringLiteral("revision_mismatch"));
        return false;
    }
    return true;
}

QJsonObject operatorBackend(Core *core, const QString &method, const QJsonObject &params)
{
    QString error;
    const auto timeline = activeTimeline(core, &error);
    if (!timeline) return failure(error);

    const auto currentRevision = revision(core, timeline);
    if (method == QStringLiteral("get_timeline")) {
        QJsonObject result{{"success", true},
                           {"timeline_uuid", timeline->uuid().toString(QUuid::WithoutBraces)},
                           {"duration_frames", timeline->duration()},
                           {"tracks", timeline->getTracksCount()},
                           {"clips", timeline->getClipsCount()},
                           {"revision", currentRevision}};
        QJsonArray tracks;
        for (const int id : timeline->getAllTracksIds()) {
            tracks.append(QJsonObject{{"id", id}, {"audio", timeline->isAudioTrack(id)}});
        }
        result.insert(QStringLiteral("track_list"), tracks);
        return result;
    }

    if (method == QStringLiteral("capabilities")) {
        return {{"success", true}, {"host", "kdenlive"}, {"timeline_backend", "TimelineModel"},
                {"methods", QJsonArray{"capabilities", "get_timeline", "insert_clip", "move_clip", "trim_clip", "remove_clip"}},
                {"revision", currentRevision}};
    }

    QJsonObject result;
    if (!checkRevision(params, currentRevision, &result)) return result;

    if (method == QStringLiteral("insert_clip")) {
        const QString binClipId = params.value(QStringLiteral("bin_clip_id")).toString();
        const int trackId = params.value(QStringLiteral("track_id")).toInt(-1);
        const int position = params.value(QStringLiteral("position")).toInt(-1);
        const bool useTargets = params.value(QStringLiteral("use_targets")).toBool(false);
        const int finalMove = params.contains(QStringLiteral("final_move")) ? params.value(QStringLiteral("final_move")).toInt() : -1;
        if (binClipId.isEmpty() || trackId < 0 || position < 0) return failure(QStringLiteral("invalid_insert_clip_params"));
        int insertedId = -1;
        const bool ok = timeline->requestClipInsertion(binClipId, trackId, position, insertedId, true, true, useTargets, finalMove);
        return ok ? QJsonObject{{"success", true}, {"clip_id", insertedId}, {"revision", revision(core, timeline)}} : failure(QStringLiteral("insert_rejected"));
    }

    if (method == QStringLiteral("move_clip")) {
        const int clipId = params.value("clip_id").toInt(-1);
        const int trackId = params.value("track_id").toInt(-1);
        const int position = params.value("position").toInt(-1);
        if (clipId < 0 || trackId < 0 || position < 0) return failure(QStringLiteral("invalid_move_clip_params"));
        const bool ok = timeline->requestClipMove(clipId, trackId, position, true, true, true);
        return ok ? QJsonObject{{"success", true}, {"revision", revision(core, timeline)}} : failure(QStringLiteral("move_rejected"));
    }
    if (method == QStringLiteral("trim_clip")) {
        const int clipId = params.value("clip_id").toInt(-1);
        const int size = params.value("size").toInt(-1);
        const bool right = params.value("right").toBool(true);
        if (clipId < 0 || size < 1) return failure(QStringLiteral("invalid_trim_params"));
        const int resultSize = timeline->requestItemResize(clipId, size, right, true);
        return resultSize >= 0 ? QJsonObject{{"success", true}, {"size", resultSize}, {"revision", revision(core, timeline)}} : failure(QStringLiteral("trim_rejected"));
    }
    if (method == QStringLiteral("remove_clip")) {
        const int clipId = params.value("clip_id").toInt(-1);
        if (clipId < 0) return failure(QStringLiteral("invalid_remove_clip_params"));
        return timeline->requestItemDeletion(clipId, true)
            ? QJsonObject{{"success", true}, {"revision", revision(core, timeline)}}
            : failure(QStringLiteral("remove_rejected"));
    }
    return failure(QStringLiteral("unsupported_method"));
}

} // namespace

Backend makeKdenliveBackend(Core *core)
{
    return [core](const QString &method, const QJsonObject &params) { return operatorBackend(core, method, params); };
}

} // namespace KdenliveLiveControl
