/*
    Copyright (C) 2020-21 Sebastian J. Wolf and other contributors
    Forked in 2026 by RootGPT

    This file is part of RooTelegram, a fork of the Fernschreiber project
    (https://github.com/Wunderfitz/harbour-fernschreiber), which is
    licensed under the GNU General Public License v3.0. The original
    license is available at:
    https://github.com/Wunderfitz/harbour-fernschreiber/blob/master/LICENSE

    RooTelegram is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    RooTelegram is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with RooTelegram. If not, see <http://www.gnu.org/licenses/>.
*/

#include "rootelegramutils.h"
#include "oggopus.h"
#include <QMap>
#include <QVariant>
#include <QAudioEncoderSettings>
#include <QStandardPaths>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QSaveFile>
#include <QUrl>
#include <QUrlQuery>
#include <QDateTime>
#include <QTimer>
#include <QGeoCoordinate>
#include <QGeoLocation>
#include <QImage>
#include <QImageReader>
#include <QImageIOHandler>
#include <QTransform>
#include <QPainter>
#include <QSysInfo>
#include <QNetworkRequest>
#include <QNetworkReply>

#define DEBUG_MODULE RooTelegramUtils
#include "debuglog.h"

namespace {
    const QString _TYPE("@type");
    const QString TEXT("text");
    const QString EMOJI("emoji");
    const QString ANIMATED_EMOJI("animated_emoji");
    const QString STICKER("sticker");
    const QString USER_ID("user_id");

    const QString MESSAGE_SENDER_TYPE_USER("messageSenderUser");

    const QString MESSAGE_CONTENT_TYPE_TEXT("messageText");
    const QString MESSAGE_CONTENT_TYPE_STICKER("messageSticker");
    const QString MESSAGE_CONTENT_TYPE_ANIMATED_EMOJI("messageAnimatedEmoji");
    const QString MESSAGE_CONTENT_TYPE_PHOTO("messagePhoto");
    const QString MESSAGE_CONTENT_TYPE_VIDEO("messageVideo");
    const QString MESSAGE_CONTENT_TYPE_VIDEO_NOTE("messageVideoNote");
    const QString MESSAGE_CONTENT_TYPE_ANIMATION("messageAnimation");
    const QString MESSAGE_CONTENT_TYPE_AUDIO("messageAudio");
    const QString MESSAGE_CONTENT_TYPE_VOICE_NOTE("messageVoiceNote");
    const QString MESSAGE_CONTENT_TYPE_DOCUMENT("messageDocument");
    const QString MESSAGE_CONTENT_TYPE_LOCATION("messageLocation");
    const QString MESSAGE_CONTENT_TYPE_VENUE("messageVenue");
}

RooTelegramUtils::RooTelegramUtils(QObject *parent)
    : QObject(parent)
    , manager(new QNetworkAccessManager(this))
{
    LOG("Initializing audio recorder...");

    QString temporaryDirectoryPath = this->getTemporaryDirectoryPath();
    QDir temporaryDirectory(temporaryDirectoryPath);
    if (!temporaryDirectory.exists()) {
        temporaryDirectory.mkpath(temporaryDirectoryPath);
    }

    // I voice note DEVONO essere OGG/Opus mono: e' un requisito dell'API
    // (td_api: "must be encoded with the Opus codec and stored inside an OGG
    // container with a single audio channel"). Fino alla 2.9 registravamo in
    // OGG/Vorbis, e i client rigidi -- Telegram iOS in testa -- mostravano un
    // messaggio vuoto.
    // "audio/opus" e' il nome esatto della tabella codec del plugin Qt
    // Multimedia di SailfishOS (libgstmediacapture.so -> opusenc): minuscolo,
    // e NON "audio/x-opus".
    // Bitrate esplicito invece di setQuality(): opusenc non ha una proprieta'
    // "quality", quindi il mapping di LowQuality non e' garantito. 32 kbps
    // mono e' la stessa configurazione gia' provata sul device.
    QAudioEncoderSettings encoderSettings;
    encoderSettings.setCodec("audio/opus");
    encoderSettings.setChannelCount(1);
    encoderSettings.setEncodingMode(QMultimedia::AverageBitRateEncoding);
    encoderSettings.setBitRate(32000);
    this->audioRecorder.setEncodingSettings(encoderSettings);
    this->audioRecorder.setContainerFormat("ogg");

    qWarning() << "[VOICENOTE] codec richiesto:" << encoderSettings.codec()
               << "- codec supportati dal backend:" << this->audioRecorder.supportedAudioCodecs()
               << "- container supportati:" << this->audioRecorder.supportedContainers();

    QMediaRecorder::Status audioRecorderStatus = this->audioRecorder.status();
    this->handleAudioRecorderStatusChanged(audioRecorderStatus);

    connect(&audioRecorder, SIGNAL(durationChanged(qlonglong)), this, SIGNAL(voiceNoteDurationChanged(qlonglong)));
    connect(&audioRecorder, SIGNAL(statusChanged(QMediaRecorder::Status)), this, SLOT(handleAudioRecorderStatusChanged(QMediaRecorder::Status)));

    this->geoPositionInfoSource = QGeoPositionInfoSource::createDefaultSource(this);
    if (this->geoPositionInfoSource) {
        LOG("Geolocation successfully initialized...");
        this->geoPositionInfoSource->setUpdateInterval(5000);
        connect(geoPositionInfoSource, SIGNAL(positionUpdated(QGeoPositionInfo)), this, SLOT(handleGeoPositionUpdated(QGeoPositionInfo)));
    } else {
        LOG("Unable to initialize geolocation!");
    }
}

RooTelegramUtils::~RooTelegramUtils()
{
    this->cleanUp();
}

// Sostituisce le sostringhe coperte da textEntityTypeSpoiler con blocchi unicode
// U+2588 della stessa lunghezza: il preview (notifica push, riga ultimo messaggio)
// non deve mostrare in chiaro il contenuto marcato come spoiler.
static QString censorSpoilersPlain(const QVariantMap &formattedText)
{
    QString text = formattedText.value("text").toString();
    const QVariantList entities = formattedText.value("entities").toList();
    if (text.isEmpty() || entities.isEmpty()) {
        return text;
    }
    QList<QPair<int, int>> spoilers; // (offset, length)
    for (const QVariant &entityVariant : entities) {
        const QVariantMap entity = entityVariant.toMap();
        if (entity.value("type").toMap().value("@type").toString() != QStringLiteral("textEntityTypeSpoiler")) {
            continue;
        }
        const int offset = entity.value("offset").toInt();
        const int length = entity.value("length").toInt();
        if (offset < 0 || length <= 0 || (offset + length) > text.length()) {
            continue;
        }
        spoilers.append(qMakePair(offset, length));
    }
    if (spoilers.isEmpty()) {
        return text;
    }
    // Reverse order to keep offsets stable as we replace.
    std::sort(spoilers.begin(), spoilers.end(), [](const QPair<int, int> &a, const QPair<int, int> &b) {
        return a.first > b.first;
    });
    for (const QPair<int, int> &sp : spoilers) {
        text.replace(sp.first, sp.second, QString(sp.second, QChar(0x2588)));
    }
    return text;
}

// TDLib 1.8.67: messageRichMessage e' un albero di PageBlock/RichText. Per
// anteprime e notifiche basta il testo: si raccolgono i richTextPlain in ordine,
// separando i blocchi con uno spazio; gli spoiler diventano █ come altrove.
static void collectRichMessageText(const QVariant &node, QString &out)
{
    if (node.type() == QVariant::List) {
        for (const QVariant &child : node.toList()) {
            collectRichMessageText(child, out);
        }
        return;
    }
    if (node.type() != QVariant::Map) {
        return;
    }
    const QVariantMap map(node.toMap());
    const QString type(map.value(_TYPE).toString());
    if (type == QStringLiteral("richTextPlain")) {
        out += map.value(TEXT).toString();
    } else if (type == QStringLiteral("richTextCustomEmoji")) {
        out += map.value(QStringLiteral("alternative_text")).toString();
    } else if (type == QStringLiteral("richTextSpoiler")) {
        QString hidden;
        collectRichMessageText(map.value(TEXT), hidden);
        out += QString(hidden.length(), QChar(0x2588));
    } else {
        for (auto it = map.constBegin(); it != map.constEnd(); ++it) {
            if (it.key() != _TYPE) {
                collectRichMessageText(it.value(), out);
            }
        }
        if (type.startsWith(QStringLiteral("pageBlock"))) {
            out += QLatin1Char(' ');
        }
    }
}

QString RooTelegramUtils::getMessageShortText(TDLibWrapper *tdLibWrapper, const QVariantMap &messageContent, const bool isChannel, const qlonglong currentUserId, const QVariantMap &messageSender)
{
    if (messageContent.isEmpty()) {
        return QString();
    }

    const QString contentType(messageContent.value(_TYPE).toString());
    const QString messageSenderType(messageSender.value(_TYPE).toString());
    const qlonglong messageSenderUserId = messageSender.value(USER_ID).toLongLong();
    const bool myself = !isChannel && (messageSenderType == MESSAGE_SENDER_TYPE_USER && messageSenderUserId == currentUserId);

    if (contentType == MESSAGE_CONTENT_TYPE_TEXT) {
        return censorSpoilersPlain(messageContent.value(TEXT).toMap());
    }
    if (contentType == QStringLiteral("messageRichMessage")) {
        QString text;
        collectRichMessageText(messageContent.value(QStringLiteral("message")).toMap().value(QStringLiteral("blocks")), text);
        return text.simplified();
    }
    if (contentType == MESSAGE_CONTENT_TYPE_STICKER) {
        return messageContent.value(STICKER).toMap().value(EMOJI).toString();
    }
    if (contentType == MESSAGE_CONTENT_TYPE_ANIMATED_EMOJI) {
        return messageContent.value(ANIMATED_EMOJI).toMap().value(STICKER).toMap().value(EMOJI).toString();
    }
    if (contentType == MESSAGE_CONTENT_TYPE_PHOTO) {
        return myself ? tr("sent a picture", "myself") : tr("sent a picture");
    }
    if (contentType == MESSAGE_CONTENT_TYPE_VIDEO) {
        return myself ? tr("sent a video", "myself") : tr("sent a video");
    }
    if (contentType == MESSAGE_CONTENT_TYPE_VIDEO_NOTE) {
        return myself ? tr("sent a video note", "myself") : tr("sent a video note");
    }
    if (contentType == MESSAGE_CONTENT_TYPE_ANIMATION) {
        return myself ? tr("sent an animation", "myself") : tr("sent an animation");
    }
    if (contentType == MESSAGE_CONTENT_TYPE_AUDIO) {
        return myself ? tr("sent an audio", "myself") : tr("sent an audio");
    }
    if (contentType == MESSAGE_CONTENT_TYPE_VOICE_NOTE) {
        return myself ? tr("sent a voice note", "myself") : tr("sent a voice note");
    }
    if (contentType == MESSAGE_CONTENT_TYPE_DOCUMENT) {
        return myself ? tr("sent a document", "myself") : tr("sent a document");
    }
    if (contentType == MESSAGE_CONTENT_TYPE_LOCATION || contentType == "messageLiveLocation") {
        return myself ? tr("sent a location", "myself") : tr("sent a location");
    }
    if (contentType == "messageContact") {
        return myself ? tr("sent a contact", "myself") : tr("sent a contact");
    }
    if (contentType == MESSAGE_CONTENT_TYPE_VENUE) {
        return myself ? tr("sent a venue", "myself") : tr("sent a venue");
    }
    if (contentType == "messageCall") {
        if (messageContent.value("discard_reason").toMap().value(_TYPE).toString() == "callDiscardReasonMissed") {
            return myself ? tr("cancelled a call", "myself") : tr("missed a call");
        }
        return myself ? tr("started a call", "myself") : tr("started a call");
    }
    if (contentType == "messageContactRegistered") {
        return myself ? tr("have registered with Telegram", "myself") : tr("has registered with Telegram");
    }
    if (contentType == "messageChatJoinByLink" || contentType == "messageChatJoinByRequest") {
        return myself ? tr("joined this chat", "myself") : tr("joined this chat");
    }
    if (contentType == "messageChatAddMembers") {
        if (messageSenderType == MESSAGE_SENDER_TYPE_USER && messageSenderUserId == messageContent.value("member_user_ids").toList().at(0).toLongLong()) {
            return myself ? tr("were added to this chat", "myself") : tr("was added to this chat");
        } else {
            QVariantList memberUserIds = messageContent.value("member_user_ids").toList();
            QString addedUserNames;
            for (int i = 0; i < memberUserIds.size(); i++) {
                if (i > 0) {
                    addedUserNames += ", ";
                }
                addedUserNames += getUserName(tdLibWrapper->getUserInformation(memberUserIds.at(i).toString()));
            }
            return myself ? tr("have added %1 to the chat", "myself").arg(addedUserNames) : tr("has added %1 to the chat").arg(addedUserNames);
        }
    }
    if (contentType == "messageChatDeleteMember") {
        if (messageSenderType == MESSAGE_SENDER_TYPE_USER && messageSenderUserId == messageContent.value("user_id").toLongLong()) {
            return myself ? tr("left this chat", "myself") : tr("left this chat");
        } else {
            return myself ? tr("have removed %1 from the chat", "myself").arg(getUserName(tdLibWrapper->getUserInformation(messageContent.value("user_id").toString()))) : tr("has removed %1 from the chat").arg(getUserName(tdLibWrapper->getUserInformation(messageContent.value("user_id").toString())));
        }
    }
    if (contentType == "messageChatChangeTitle") {
        return myself ? tr("changed the chat title", "myself") : tr("changed the chat title");
    }
    if (contentType == "messagePoll") {
        if(messageContent.value("poll").toMap().value("type").toMap().value("@type").toString() == "pollTypeQuiz") {
            return myself ? tr("sent a quiz", "myself") : tr("sent a quiz");
        }
        return myself ? tr("sent a poll", "myself") : tr("sent a poll");
    }
    if (contentType == "messageBasicGroupChatCreate" || contentType == "messageSupergroupChatCreate") {
        return myself ? tr("created this group", "myself") : tr("created this group");
    }
    if (contentType == "messageChatChangePhoto") {
        return myself ? tr("changed the chat photo", "myself") : tr("changed the chat photo");
    }
    if (contentType == "messageChatDeletePhoto") {
        return myself ? tr("deleted the chat photo", "myself") : tr("deleted the chat photo");
    }
    if (contentType == "messageChatSetTtl") {
        return myself ? tr("changed the secret chat TTL setting", "myself") : tr("changed the secret chat TTL setting");
    }
    if (contentType == "messageChatUpgradeFrom" || contentType == "messageChatUpgradeTo") {
        return myself ? tr("upgraded this group to a supergroup", "myself") : tr("upgraded this group to a supergroup");
    }
    if (contentType == "messageCustomServiceAction") {
        return messageContent.value(TEXT).toString();
    }
    if (contentType == "messagePinMessage") {
        return myself ? tr("changed the pinned message", "myself") : tr("changed the pinned message");
    }
    if (contentType == "messageVideoChatStarted") {
        return myself ? tr("started a video chat", "myself") : tr("started a video chat");
    }
    if (contentType == "messageVideoChatEnded") {
        return myself ? tr("ended the video chat", "myself") : tr("ended the video chat");
    }
    if (contentType == "messageVideoChatScheduled") {
        return myself ? tr("scheduled a video chat", "myself") : tr("scheduled a video chat");
    }
    if (contentType == "messageInviteVideoChatParticipants") {
        return myself ? tr("invited participants to the video chat", "myself") : tr("invited participants to the video chat");
    }
    if (contentType == "messageChatSetTheme") {
        return myself ? tr("changed the chat theme", "myself") : tr("changed the chat theme");
    }
    if (contentType == "messageChatSetBackground") {
        return myself ? tr("changed the chat background", "myself") : tr("changed the chat background");
    }
    if (contentType == "messageExpiredPhoto") {
        return myself ? tr("sent a self-destructing photo that is expired", "myself") : tr("sent a self-destructing photo that is expired");
    }
    if (contentType == "messageExpiredVideo") {
        return myself ? tr("sent a self-destructing video that is expired", "myself") : tr("sent a self-destructing video that is expired");
    }
    if (contentType == "messageScreenshotTaken") {
        return myself ? tr("created a screenshot in this chat", "myself") : tr("created a screenshot in this chat");
    }
    if (contentType == "messageGameScore") {
        qint32 score = messageContent.value("score").toInt();
        return myself ? tr("scored %Ln points", "myself", score) : tr("scored %Ln points", "", score);
    }
    if (contentType == "messageGame") {
        return myself ? tr("sent a game", "myself") : tr("sent a game");
    }
    if (contentType == "messageUnsupported") {
        return myself ? tr("sent an unsupported message", "myself") : tr("sent an unsupported message");
    }

    return myself ? tr("sent an unsupported message: %1", "myself").arg(contentType.mid(7)) : tr("sent an unsupported message: %1").arg(contentType.mid(7));
}

QString RooTelegramUtils::getUserName(const QVariantMap &userInformation)
{
    const QString firstName = userInformation.value("first_name").toString();
    const QString lastName = userInformation.value("last_name").toString();
    return QString(firstName + " " + lastName).trimmed();
}

void RooTelegramUtils::startRecordingVoiceNote()
{
    LOG("Start recording voice note...");
    QDateTime thisIsNow = QDateTime::currentDateTime();
    this->audioRecorder.setOutputLocation(QUrl::fromLocalFile(this->getTemporaryDirectoryPath() + "/voicenote-" + thisIsNow.toString("yyyy-MM-dd-HH-mm-ss-zzz") + ".ogg"));
    this->audioRecorder.setVolume(1);
    this->audioRecorder.record();
}

void RooTelegramUtils::stopRecordingVoiceNote()
{
    LOG("Stop recording voice note...");
    this->audioRecorder.stop();
}

QString RooTelegramUtils::newCapturePath(const QString &prefix, const QString &suffix)
{
    const QString dirPath = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + "/camera";
    QDir dir(dirPath);
    dir.mkpath(".");
    // Gli scatti e i video vecchi di piu' di un giorno sono gia' stati inviati (o scartati).
    const QDateTime limit = QDateTime::currentDateTime().addDays(-1);
    for (const QFileInfo &info : dir.entryInfoList(QStringList() << "IMG_*.jpg" << "VID_*.mp4" << "VN_*", QDir::Files)) {
        if (info.lastModified() < limit) {
            QFile::remove(info.absoluteFilePath());
        }
    }
    return dirPath + "/" + prefix + QDateTime::currentDateTime().toString("yyyyMMdd_HHmmss_zzz") + suffix;
}

QString RooTelegramUtils::newCameraCapturePath()
{
    return this->newCapturePath("IMG_", ".jpg");
}

QString RooTelegramUtils::newVideoCapturePath()
{
    return this->newCapturePath("VID_", ".mp4");
}

void RooTelegramUtils::discardRecordingLater(const QString &path)
{
    const QString cleanPath = QDir::cleanPath(path);
    const QString cameraPath = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + "/camera/";
    if (!cleanPath.startsWith(cameraPath) && !cleanPath.startsWith(this->getTemporaryDirectoryPath() + "/voicenote-")) {
        return;
    }
    QTimer::singleShot(3000, this, [cleanPath]() {
        QFile::remove(cleanPath);
        QFile::remove(cleanPath + ".jpg"); // anteprima del videomessaggio
    });
}

bool RooTelegramUtils::mirrorCameraCapture(const QString &path)
{
    QImageReader reader(path);
    // gst-droid puo' aver ruotato i pixel o scritto solo l'EXIF Orientation: leggendo
    // con autoTransform si specchia sempre l'immagine come la si vede, e il file nuovo
    // (senza EXIF) resta dritto.
    reader.setAutoTransform(true);
    const QImage image = reader.read();
    if (image.isNull()) {
        WARN("mirrorCameraCapture: cannot read" << path);
        return false;
    }
    if (!image.mirrored(true, false).save(path, "JPG", 92)) {
        WARN("mirrorCameraCapture: save failed" << path);
        return false;
    }
    return true;
}

bool RooTelegramUtils::appendVoiceNote(const QString &path, const QString &segmentPath)
{
    QFile base(path);
    QFile segment(segmentPath);
    if (!base.open(QIODevice::ReadOnly) || !segment.open(QIODevice::ReadOnly)) {
        WARN("appendVoiceNote: cannot read" << path << segmentPath);
        return false;
    }
    std::string joined;
    if (!OggOpus::append(base.readAll().toStdString(), segment.readAll().toStdString(), joined)) {
        WARN("appendVoiceNote: not joinable" << base.size() << segment.size());
        return false;
    }
    base.close();
    QSaveFile output(path);
    return output.open(QIODevice::WriteOnly)
            && output.write(joined.data(), (qint64)joined.size()) == (qint64)joined.size()
            && output.commit();
}

QString RooTelegramUtils::voiceNotePath()
{
    return this->audioRecorder.outputLocation().toLocalFile();
}

RooTelegramUtils::VoiceNoteRecordingState RooTelegramUtils::getVoiceNoteRecordingState()
{
    return this->voiceNoteRecordingState;
}

void RooTelegramUtils::startGeoLocationUpdates()
{
    if (this->geoPositionInfoSource) {
        this->geoPositionInfoSource->startUpdates();
    }
}

void RooTelegramUtils::stopGeoLocationUpdates()
{
    if (this->geoPositionInfoSource) {
        this->geoPositionInfoSource->stopUpdates();
    }
}

bool RooTelegramUtils::supportsGeoLocation()
{
    return this->geoPositionInfoSource;
}

QString RooTelegramUtils::getSailfishOSVersion()
{
    return QSysInfo::productVersion();
}

QString RooTelegramUtils::padImageToVerticalStory(const QString &imagePath, int rotationDegrees)
{
    QString localPath = imagePath;
    if (localPath.startsWith("file://")) {
        localPath = QUrl(localPath).toLocalFile();
    }
    // QImage(path) NON applica l'orientamento EXIF: la fotocamera salva spesso i
    // pixel coricati + un tag di rotazione, per cui senza autotransform la foto
    // finirebbe sdraiata nella storia (bug originale). QImageReader con
    // setAutoTransform raddrizza in lettura.
    QImageReader reader(localPath);
    reader.setAutoTransform(true);
    const bool hadExifTransform = (reader.transformation() != QImageIOHandler::TransformationNone);
    QImage image = reader.read();
    if (image.isNull()) {
        WARN("padImageToVerticalStory: cannot load" << localPath << reader.errorString());
        return imagePath;
    }
    // Rotazione manuale aggiuntiva (gradi orari) richiesta dall'utente dal pulsante.
    const int rot = ((rotationDegrees % 360) + 360) % 360;
    if (rot != 0) {
        QTransform t;
        t.rotate(rot);
        image = image.transformed(t, Qt::SmoothTransformation);
    }
    // Le storie Telegram sono ESATTAMENTE 1080x1920 (9:16): qualunque altra
    // proporzione viene croppata dai client (landscape ai lati, portrait alto/basso).
    // Se l'immagine è già ~9:16 la lasciamo com'è; altrimenti la scaliamo dentro la
    // tela 1080x1920 mantenendo le proporzioni (immagine INTERA) e riempiamo il resto
    // con bande nere — dove servono (sopra/sotto o ai lati).
    const int canvasWidth = 1080;
    const int canvasHeight = 1920;
    const double targetRatio = static_cast<double>(canvasWidth) / canvasHeight; // 0.5625
    const double imageRatio = static_cast<double>(image.width()) / image.height();
    // Scorciatoia solo se non c'è NIENTE da incidere: né rotazione utente, né
    // transform EXIF da bruciare nei pixel, e già ~9:16. Altrimenti dobbiamo
    // salvare un file con i pixel già raddrizzati (non possiamo affidarci all'EXIF
    // del file originale, che è la causa del bug).
    if (rot == 0 && !hadExifTransform && qAbs(imageRatio - targetRatio) < 0.01) {
        return imagePath;
    }
    const QImage scaled = image.scaled(canvasWidth, canvasHeight, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    QImage canvas(canvasWidth, canvasHeight, QImage::Format_RGB32);
    canvas.fill(Qt::black);
    QPainter painter(&canvas);
    painter.drawImage((canvasWidth - scaled.width()) / 2,
                      (canvasHeight - scaled.height()) / 2, scaled);
    painter.end();

    const QString outDir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    QDir().mkpath(outDir);
    const QString outPath = outDir + "/story_letterbox_"
            + QString::number(QDateTime::currentMSecsSinceEpoch()) + ".jpg";
    if (!canvas.save(outPath, "JPG", 92)) {
        WARN("padImageToVerticalStory: save failed" << outPath);
        return imagePath;
    }
    LOG("padImageToVerticalStory: padded to 9:16" << canvasWidth << "x" << canvasHeight << "imgRatio" << imageRatio);
    return outPath;
}

int RooTelegramUtils::imageDisplayRotation(const QString &imagePath)
{
    QString localPath = imagePath;
    if (localPath.startsWith("file://")) {
        localPath = QUrl(localPath).toLocalFile();
    }
    QImageReader reader(localPath);
    // Solo la componente di rotazione del transform EXIF (i mirror, rari nelle
    // foto da fotocamera, vengono ignorati: l'anteprima resterebbe coerente
    // nell'orientamento, che è ciò che conta per il pulsante "ruota").
    switch (reader.transformation()) {
    case QImageIOHandler::TransformationRotate90:
    case QImageIOHandler::TransformationMirrorAndRotate90:
    case QImageIOHandler::TransformationFlipAndRotate90:
        return 90;
    case QImageIOHandler::TransformationRotate180:
        return 180;
    case QImageIOHandler::TransformationRotate270:
        return 270;
    default:
        return 0;
    }
}

void RooTelegramUtils::initiateReverseGeocode(double latitude, double longitude)
{
    LOG("Initiating reverse geocode:" << latitude << longitude);
    QUrl url = QUrl("https://nominatim.openstreetmap.org/reverse");
    QUrlQuery urlQuery;
    urlQuery.addQueryItem("lat", QString::number(latitude));
    urlQuery.addQueryItem("lon", QString::number(longitude));
    urlQuery.addQueryItem("format", "json");
    url.setQuery(urlQuery);
    QNetworkRequest request(url);
    request.setHeader(QNetworkRequest::UserAgentHeader, "RooTelegram (Sailfish OS)");
    request.setRawHeader(QByteArray("Accept"), QByteArray("application/json"));
    request.setRawHeader(QByteArray("Accept-Charset"), QByteArray("utf-8"));
    request.setRawHeader(QByteArray("Connection"), QByteArray("close"));
    request.setRawHeader(QByteArray("Cache-Control"), QByteArray("max-age=0"));
    QNetworkReply *reply = manager->get(request);
    connect(reply, SIGNAL(finished()), this, SLOT(handleReverseGeocodeFinished()));
}

void RooTelegramUtils::handleAudioRecorderStatusChanged(QMediaRecorder::Status status)
{
    LOG("Audio recorder status changed:" << status);
    switch (status) {
    case QMediaRecorder::UnavailableStatus:
    case QMediaRecorder::UnloadedStatus:
    case QMediaRecorder::LoadingStatus:
        this->voiceNoteRecordingState = VoiceNoteRecordingState::Unavailable;
        break;
    case QMediaRecorder::LoadedStatus:
    case QMediaRecorder::PausedStatus:
        this->voiceNoteRecordingState = VoiceNoteRecordingState::Ready;
        break;
    case QMediaRecorder::StartingStatus:
        this->voiceNoteRecordingState = VoiceNoteRecordingState::Starting;
        break;
    case QMediaRecorder::FinalizingStatus:
        this->voiceNoteRecordingState = VoiceNoteRecordingState::Stopping;
        break;
    case QMediaRecorder::RecordingStatus:
        this->voiceNoteRecordingState = VoiceNoteRecordingState::Recording;
        break;
    }
    emit voiceNoteRecordingStateChanged(this->voiceNoteRecordingState);
}

void RooTelegramUtils::handleGeoPositionUpdated(const QGeoPositionInfo &info)
{
    LOG("Geo position was updated");
    QVariantMap positionInformation;
    if (info.hasAttribute(QGeoPositionInfo::HorizontalAccuracy)) {
        positionInformation.insert("horizontalAccuracy", info.attribute(QGeoPositionInfo::HorizontalAccuracy));
    } else {
        positionInformation.insert("horizontalAccuracy", 0);
    }
    if (info.hasAttribute(QGeoPositionInfo::VerticalAccuracy)) {
        positionInformation.insert("verticalAccuracy", info.attribute(QGeoPositionInfo::VerticalAccuracy));
    } else {
        positionInformation.insert("verticalAccuracy", 0);
    }
    QGeoCoordinate geoCoordinate = info.coordinate();
    positionInformation.insert("latitude", geoCoordinate.latitude());
    positionInformation.insert("longitude", geoCoordinate.longitude());

    this->initiateReverseGeocode(geoCoordinate.latitude(), geoCoordinate.longitude());

    emit newPositionInformation(positionInformation);
}

void RooTelegramUtils::handleReverseGeocodeFinished()
{
    qDebug() << "RooTelegramUtils::handleReverseGeocodeFinished";
    QNetworkReply *reply = qobject_cast<QNetworkReply *>(sender());
    reply->deleteLater();
    if (reply->error() != QNetworkReply::NoError) {
        return;
    }

    QJsonDocument jsonDocument = QJsonDocument::fromJson(reply->readAll());
    qDebug().noquote() << jsonDocument.toJson(QJsonDocument::Indented);
    if (jsonDocument.isObject()) {
        QJsonObject responseObject = jsonDocument.object();
        emit newGeocodedAddress(responseObject.value("display_name").toString());
    }
}

void RooTelegramUtils::cleanUp()
{
    if (this->geoPositionInfoSource) {
        this->geoPositionInfoSource->stopUpdates();
    }
    QString temporaryDirectoryPath = this->getTemporaryDirectoryPath();
    QDirIterator temporaryDirectoryIterator(temporaryDirectoryPath, QDir::Files | QDir::NoDotAndDotDot | QDir::NoSymLinks, QDirIterator::Subdirectories);
    while (temporaryDirectoryIterator.hasNext()) {
        QString nextFilePath = temporaryDirectoryIterator.next();
        if (QFile::remove(nextFilePath)) {
            LOG("Temporary file removed " << nextFilePath);
        } else {
            LOG("Error removing temporary file " << nextFilePath);
        }
    }
}

QString RooTelegramUtils::getTemporaryDirectoryPath()
{
    return QStandardPaths::writableLocation(QStandardPaths::TempLocation) + "/harbour-rootelegram";
}
