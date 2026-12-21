/*
    Copyright (C) 2026 RootGPT

    This file is part of RooTelegram.

    RooTelegram is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.
*/
#include "videotranscoder.h"

#include <QFileInfo>
#include <QFile>
#include <QUrl>
#include <QStandardPaths>
#include <QDir>
#include <QDateTime>
#include <QDebug>
#include <QRegularExpression>
#include <QImage>
#include <QImageReader>
#include <QPainter>
#include <QLinearGradient>
#include <QColor>
#include <QTransform>
#include <QtMath>

namespace {
// Installato dal .pro in /usr/share/<TARGET>/bin/ffmpeg.
const QString FFMPEG_BIN = QStringLiteral("/usr/share/harbour-rootelegram/bin/ffmpeg");
}

VideoTranscoder::VideoTranscoder(QObject *parent)
    : QObject(parent), m_proc(nullptr), m_durationSec(0), m_cancelled(false),
      m_frameProc(nullptr), m_frameTime(0), m_frameMaxSide(720), m_framePending(false),
      m_frameRunningTime(0)
{
}

VideoTranscoder::~VideoTranscoder()
{
    if (m_proc && m_proc->state() != QProcess::NotRunning) {
        m_proc->kill();
        m_proc->waitForFinished(2000);
    }
}

QString VideoTranscoder::ffmpegPath() const
{
    return FFMPEG_BIN;
}

bool VideoTranscoder::available() const
{
    QFileInfo fi(FFMPEG_BIN);
    return fi.exists() && fi.isExecutable();
}

QVariantMap VideoTranscoder::probeVideo(const QString &inputPath)
{
    QVariantMap result;
    if (!available()) {
        return result;
    }
    QString in = inputPath;
    if (in.startsWith(QStringLiteral("file://"))) {
        in = QUrl(in).toLocalFile();
    }
    if (!QFileInfo::exists(in)) {
        return result;
    }

    // Solo `-i` senza output: ffmpeg stampa le info degli stream sullo stderr e poi
    // esce con errore ("At least one output file..."). Nessun file temporaneo, nessun
    // encoder richiesto. I metadati li leggiamo dallo stderr.
    QStringList args;
    args << QStringLiteral("-hide_banner") << QStringLiteral("-nostdin")
         << QStringLiteral("-i") << in;

    QProcess p;
    p.start(FFMPEG_BIN, args);
    if (!p.waitForStarted(3000)) {
        return result;
    }
    p.waitForFinished(6000);
    const QString err = QString::fromUtf8(p.readAllStandardError());

    QRegularExpression durRe(QStringLiteral("Duration:\\s*(\\d+):(\\d+):(\\d+)\\.(\\d+)"));
    const QRegularExpressionMatch dm = durRe.match(err);
    if (dm.hasMatch()) {
        const double secs = dm.captured(1).toInt() * 3600.0
                          + dm.captured(2).toInt() * 60.0
                          + dm.captured(3).toInt()
                          + QStringLiteral("0.%1").arg(dm.captured(4)).toDouble();
        result.insert(QStringLiteral("durationS"), secs);
    }

    // Risoluzione: prima coppia NxN preceduta da ", " in una riga "Video:" (evita
    // di agganciare i tag esadecimali tipo 0x31637661 del codec).
    QRegularExpression resRe(QStringLiteral("Video:.*?[, ](\\d{2,5})x(\\d{2,5})"));
    const QRegularExpressionMatch rm = resRe.match(err);
    if (rm.hasMatch()) {
        result.insert(QStringLiteral("width"), rm.captured(1).toInt());
        result.insert(QStringLiteral("height"), rm.captured(2).toInt());
    }

    // Rotazione del contenitore: vecchio tag "rotate : N" o il nuovo
    // "displaymatrix: rotation of -N degrees". Il segno non ci serve: a noi basta
    // sapere se è un quarto di giro (per scambiare width/height nella decisione crop).
    int rot = 0;
    QRegularExpression rotRe(QStringLiteral("rotate\\s*:\\s*(-?\\d+)"));
    const QRegularExpressionMatch rmo = rotRe.match(err);
    if (rmo.hasMatch()) {
        rot = rmo.captured(1).toInt();
    } else {
        QRegularExpression dmRe(QStringLiteral("rotation of\\s*(-?\\d+(?:\\.\\d+)?)\\s*degrees"));
        const QRegularExpressionMatch dmm = dmRe.match(err);
        if (dmm.hasMatch()) {
            rot = qRound(dmm.captured(1).toDouble());
        }
    }
    result.insert(QStringLiteral("rotation"), ((rot % 360) + 360) % 360);

    // Fotogrammi al secondo della traccia video ("…, 29.97 fps, …"): servono allo
    // sfondo sfumato della tela, che e' una sorgente e va generata alla stessa cadenza.
    QRegularExpression fpsRe(QStringLiteral("Video:.*?(\\d+(?:\\.\\d+)?) fps"));
    const QRegularExpressionMatch fm = fpsRe.match(err);
    if (fm.hasMatch()) {
        result.insert(QStringLiteral("fps"), fm.captured(1).toDouble());
    }

    return result;
}

QString VideoTranscoder::extractThumbnail(const QString &inputPath, int outWidth, int outHeight)
{
    if (!available()) {
        return QString();
    }
    QString in = inputPath;
    if (in.startsWith(QStringLiteral("file://"))) {
        in = QUrl(in).toLocalFile();
    }
    if (!QFileInfo::exists(in)) {
        return QString();
    }

    const QString cacheDir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    QDir().mkpath(cacheDir);
    const QString out = cacheDir + QStringLiteral("/rt_vthumb_")
                        + QString::number(QDateTime::currentMSecsSinceEpoch())
                        + QStringLiteral(".jpg");

    // Un solo frame, niente audio, eventualmente riscalato alle dimensioni della
    // thumbnail. mjpeg (-q:v 3 ~ buona qualità) + muxer image2.
    QStringList args;
    args << QStringLiteral("-y") << QStringLiteral("-hide_banner")
         << QStringLiteral("-nostdin") << QStringLiteral("-nostats")
         << QStringLiteral("-i") << in
         << QStringLiteral("-frames:v") << QStringLiteral("1")
         << QStringLiteral("-an");
    if (outWidth > 0 && outHeight > 0) {
        args << QStringLiteral("-vf")
             << QStringLiteral("scale=%1:%2").arg(outWidth).arg(outHeight);
    }
    args << QStringLiteral("-q:v") << QStringLiteral("3")
         << QStringLiteral("-f") << QStringLiteral("image2") << out;

    QProcess p;
    p.start(FFMPEG_BIN, args);
    if (!p.waitForStarted(3000)) {
        return QString();
    }
    p.waitForFinished(8000);

    QFileInfo fi(out);
    if (p.exitStatus() == QProcess::NormalExit && p.exitCode() == 0
            && fi.exists() && fi.size() > 0) {
        return out;
    }
    QFile::remove(out);
    return QString();
}

QString VideoTranscoder::gifCachePath(const QString &uniqueId) const
{
    const QString cacheDir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    // uniqueId TDLib è base64-like: ripuliamo i caratteri non adatti al filesystem.
    QString safe = uniqueId;
    safe.replace(QRegularExpression(QStringLiteral("[^A-Za-z0-9_-]")), QStringLiteral("_"));
    return cacheDir + QStringLiteral("/rt_gif_") + safe + QStringLiteral(".gif");
}

void VideoTranscoder::requestGifConversion(const QString &inputPath, const QString &uniqueId)
{
    if (uniqueId.isEmpty()) {
        emit gifConversionFailed(uniqueId);
        return;
    }
    if (!available()) {
        emit gifConversionFailed(uniqueId);
        return;
    }
    QString in = inputPath;
    if (in.startsWith(QStringLiteral("file://"))) {
        in = QUrl(in).toLocalFile();
    }
    if (!QFileInfo::exists(in)) {
        emit gifConversionFailed(uniqueId);
        return;
    }
    const QString out = gifCachePath(uniqueId);
    if (QFileInfo::exists(out) && QFileInfo(out).size() > 0) {
        emit gifConversionReady(uniqueId, out);   // già in cache
        return;
    }
    if (m_activeGifJobs.contains(uniqueId)) {
        return;   // conversione già in corso: il segnale arriverà al termine
    }
    m_activeGifJobs.insert(uniqueId);
    QDir().mkpath(QFileInfo(out).absolutePath());
    const QString tmpOut = out + QStringLiteral(".part");
    QFile::remove(tmpOut);

    // MP4 -> GIF animata con palette a 2 passaggi in un solo grafo: fps ridotto e
    // larghezza cappata (le GIF di chat non servono enormi), lanczos + palettegen/
    // paletteuse per una qualità decente. Dimensioni pari (-2) richieste dall'encoder.
    QStringList args;
    args << QStringLiteral("-y") << QStringLiteral("-hide_banner")
         << QStringLiteral("-nostdin") << QStringLiteral("-nostats")
         << QStringLiteral("-i") << in
         << QStringLiteral("-filter_complex")
         << QStringLiteral("fps=15,scale='min(420,iw)':-2:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse")
         << QStringLiteral("-f") << QStringLiteral("gif") << tmpOut;

    QProcess *p = new QProcess(this);
    connect(p, static_cast<void (QProcess::*)(int, QProcess::ExitStatus)>(&QProcess::finished),
            this, [this, p, uniqueId, out, tmpOut](int exitCode, QProcess::ExitStatus status) {
        m_activeGifJobs.remove(uniqueId);
        const bool ok = (status == QProcess::NormalExit) && (exitCode == 0)
                        && QFileInfo::exists(tmpOut) && QFileInfo(tmpOut).size() > 0;
        if (ok) {
            QFile::remove(out);
            if (QFile::rename(tmpOut, out)) {
                emit gifConversionReady(uniqueId, out);
            } else {
                QFile::remove(tmpOut);
                emit gifConversionFailed(uniqueId);
            }
        } else {
            QFile::remove(tmpOut);
            emit gifConversionFailed(uniqueId);
        }
        p->deleteLater();
    });
    connect(p, &QProcess::errorOccurred, this, [this, p, uniqueId, tmpOut](QProcess::ProcessError) {
        m_activeGifJobs.remove(uniqueId);
        QFile::remove(tmpOut);
        emit gifConversionFailed(uniqueId);
        p->deleteLater();
    });
    p->start(FFMPEG_BIN, args);
}

void VideoTranscoder::convertVideoNote(const QString &inputPath, int rotation)
{
    const QFileInfo input(inputPath);
    if (!available() || !input.exists() || input.size() == 0) {
        qWarning() << "[VIDEONOTE] niente da convertire:" << inputPath << input.size();
        emit videoNoteFailed(inputPath);
        return;
    }
    const QString out = input.absolutePath() + QStringLiteral("/VN_")
            + QString::number(QDateTime::currentMSecsSinceEpoch()) + QStringLiteral(".mp4");
    QString square;
    for (int degrees = ((rotation % 360) + 360) % 360; degrees >= 90; degrees -= 90) {
        square += QStringLiteral("transpose=1,");
    }
    square += QStringLiteral("crop='min(iw,ih)':'min(iw,ih)',scale=384:384,setsar=1");
    // ffmpeg raddrizza da solo secondo il tag di rotazione. Due uscite in un passaggio:
    // il video e il primo fotogramma per l'anteprima.
    QStringList args;
    args << QStringLiteral("-y") << QStringLiteral("-hide_banner")
         << QStringLiteral("-nostdin") << QStringLiteral("-nostats")
         << QStringLiteral("-i") << inputPath
         << QStringLiteral("-t") << QStringLiteral("60")
         << QStringLiteral("-vf") << square + QStringLiteral(",format=yuv420p")
         << QStringLiteral("-c:v") << QStringLiteral("libx264")
         << QStringLiteral("-preset") << QStringLiteral("veryfast")
         << QStringLiteral("-crf") << QStringLiteral("25")
         << QStringLiteral("-maxrate") << QStringLiteral("1000k")
         << QStringLiteral("-bufsize") << QStringLiteral("2000k")
         << QStringLiteral("-c:a") << QStringLiteral("aac")
         << QStringLiteral("-ac") << QStringLiteral("1")
         << QStringLiteral("-b:a") << QStringLiteral("64k")
         << QStringLiteral("-movflags") << QStringLiteral("+faststart")
         << out
         << QStringLiteral("-frames:v") << QStringLiteral("1") << QStringLiteral("-an")
         << QStringLiteral("-vf") << square
         << QStringLiteral("-q:v") << QStringLiteral("3")
         << QStringLiteral("-f") << QStringLiteral("image2") << videoNoteThumbnailPath(out);

    QProcess *p = new QProcess(this);
    connect(p, static_cast<void (QProcess::*)(int, QProcess::ExitStatus)>(&QProcess::finished),
            this, [this, p, inputPath, out](int exitCode, QProcess::ExitStatus status) {
        if (status == QProcess::NormalExit && exitCode == 0 && QFileInfo(out).size() > 0) {
            emit videoNoteReady(inputPath, out);
        } else {
            qWarning() << "[VIDEONOTE] ffmpeg" << exitCode << p->readAllStandardError().right(400);
            QFile::remove(out);
            QFile::remove(videoNoteThumbnailPath(out));
            emit videoNoteFailed(inputPath);
        }
        p->deleteLater();
    });
    connect(p, &QProcess::errorOccurred, this, [this, p, inputPath](QProcess::ProcessError err) {
        if (err == QProcess::FailedToStart) { // negli altri casi arriva anche finished()
            emit videoNoteFailed(inputPath);
            p->deleteLater();
        }
    });
    p->start(FFMPEG_BIN, args);
}

void VideoTranscoder::cropToVerticalStory(const QString &inputPath, double durationSec,
                                          int userRotation, bool doCrop)
{
    if (m_proc && m_proc->state() != QProcess::NotRunning) {
        emit error(tr("A video conversion is already in progress."));
        return;
    }
    if (!available()) {
        emit error(tr("Video converter not available."));
        return;
    }

    QString in = inputPath;
    if (in.startsWith(QStringLiteral("file://"))) {
        in = QUrl(in).toLocalFile();
    }
    if (!QFileInfo::exists(in)) {
        emit error(tr("Source video not found."));
        return;
    }

    m_durationSec = durationSec;
    m_cancelled = false;
    m_stderrTail.clear();

    // Output temporaneo dedicato; pulisco un eventuale residuo precedente.
    if (!m_outputPath.isEmpty()) {
        QFile::remove(m_outputPath);
    }
    const QString tmpDir = QStandardPaths::writableLocation(QStandardPaths::TempLocation);
    m_outputPath = tmpDir + QStringLiteral("/rt_story_")
                   + QString::number(QDateTime::currentMSecsSinceEpoch())
                   + QStringLiteral(".mp4");

    // Catena filtri costruita in base a rotazione utente + necessità di crop.
    // ffmpeg applica da solo l'autorotate del tag MP4 PRIMA del filtergraph (e lo
    // azzera in output), quindi qui aggiungiamo solo il delta dell'utente via
    // transpose. transpose=1 = 90° orari, transpose=2 = 90° antiorari; 180° = due
    // transpose. Dopo le rotazioni iw/ih sono già le dimensioni FINALI, perciò il
    // crop landscape (iw>ih, nessuna virgola da escapare) è valido quando doCrop.
    QStringList filters;
    const int rot = ((userRotation % 360) + 360) % 360;
    if (rot == 90) {
        filters << QStringLiteral("transpose=1");
    } else if (rot == 180) {
        filters << QStringLiteral("transpose=1") << QStringLiteral("transpose=1");
    } else if (rot == 270) {
        filters << QStringLiteral("transpose=2");
    }
    if (doCrop) {
        // Center-crop ai lati a 9:16 -> scale 720x1280 -> SAR 1:1 pulito.
        filters << QStringLiteral("crop=ih*9/16:ih:(iw-ih*9/16)/2:0")
                << QStringLiteral("scale=720:1280") << QStringLiteral("setsar=1");
    } else {
        // Solo rotazione: niente scale forzato (non deformare un portrait); yuv420p
        // richiede dimensioni pari, garantite dalle dimensioni originali della camera.
        filters << QStringLiteral("setsar=1");
    }
    const QString vf = filters.join(QStringLiteral(","));

    // H.264 high yuv420p veryfast crf23, AAC, faststart.
    QStringList args;
    args << QStringLiteral("-y") << QStringLiteral("-hide_banner")
         << QStringLiteral("-nostdin") << QStringLiteral("-nostats")
         << QStringLiteral("-i") << in
         << QStringLiteral("-vf") << vf
         << QStringLiteral("-c:v") << QStringLiteral("libx264")
         << QStringLiteral("-profile:v") << QStringLiteral("high")
         << QStringLiteral("-pix_fmt") << QStringLiteral("yuv420p")
         << QStringLiteral("-preset") << QStringLiteral("veryfast")
         << QStringLiteral("-crf") << QStringLiteral("23")
         << QStringLiteral("-c:a") << QStringLiteral("aac")
         << QStringLiteral("-b:a") << QStringLiteral("128k")
         << QStringLiteral("-movflags") << QStringLiteral("+faststart")
         << QStringLiteral("-progress") << QStringLiteral("pipe:1")
         << m_outputPath;

    startStoryProcess(args);
}

void VideoTranscoder::startStoryProcess(const QStringList &args)
{
    // Il processo della conversione precedente (gia' finito) si libera qui.
    if (m_proc) {
        m_proc->deleteLater();
        m_proc = nullptr;
    }
    m_proc = new QProcess(this);
    // stdout = righe -progress (key=value); stderr = log/errori ffmpeg.
    m_proc->setProcessChannelMode(QProcess::SeparateChannels);
    // Connect stile SIGNAL/SLOT: QOverload non esiste in Qt 5.6 (Sailfish).
    connect(m_proc, SIGNAL(readyReadStandardOutput()), this, SLOT(onReadyReadProgress()));
    connect(m_proc, SIGNAL(finished(int,QProcess::ExitStatus)), this, SLOT(onProcessFinished(int,QProcess::ExitStatus)));
    connect(m_proc, SIGNAL(errorOccurred(QProcess::ProcessError)), this, SLOT(onProcessError(QProcess::ProcessError)));

    emit progress(0.0);
    m_proc->start(FFMPEG_BIN, args);
}

void VideoTranscoder::cancel()
{
    m_cancelled = true;
    if (m_proc && m_proc->state() != QProcess::NotRunning) {
        m_proc->kill();
    }
    if (!m_outputPath.isEmpty()) {
        QFile::remove(m_outputPath);
    }
}

void VideoTranscoder::onReadyReadProgress()
{
    if (!m_proc) {
        return;
    }
    // ffmpeg -progress emette blocchi di key=value; ci interessa out_time_us.
    while (m_proc->canReadLine()) {
        const QByteArray line = m_proc->readLine().trimmed();
        if (line.startsWith("out_time_us=") || line.startsWith("out_time_ms=")) {
            const bool isMs = line.startsWith("out_time_ms=");
            bool ok = false;
            const qlonglong val = line.mid(line.indexOf('=') + 1).toLongLong(&ok);
            if (ok && m_durationSec > 0) {
                // NB: ffmpeg etichetta "out_time_ms" ma il valore è in microsecondi.
                const double seconds = val / 1000000.0;
                double pct = (seconds / m_durationSec) * 100.0;
                if (pct < 0.0) pct = 0.0;
                if (pct > 99.0) pct = 99.0; // 100 lo emettiamo a fine processo
                emit progress(pct);
            }
            Q_UNUSED(isMs)
        }
    }
}

void VideoTranscoder::onProcessFinished(int exitCode, QProcess::ExitStatus status)
{
    if (m_proc) {
        m_stderrTail = m_proc->readAllStandardError();
    }
    if (m_cancelled) {
        return;
    }
    QFileInfo out(m_outputPath);
    if (status == QProcess::NormalExit && exitCode == 0 && out.exists() && out.size() > 0) {
        emit progress(100.0);
        emit finished(m_outputPath);
    } else {
        QString tail = QString::fromUtf8(m_stderrTail).trimmed();
        tail = tail.section('\n', -3); // ultime righe utili
        emit error(tail.isEmpty() ? tr("Video conversion failed.") : tail);
    }
}

void VideoTranscoder::onProcessError(QProcess::ProcessError err)
{
    Q_UNUSED(err)
    if (m_cancelled) {
        return;
    }
    emit error(tr("Could not start the video converter."));
}

// ═══════════════════════════════════════════════════════════════════════════
// Tela 9:16 delle storie (21/12/2026)
// ═══════════════════════════════════════════════════════════════════════════
namespace {

QString localPathOf(const QString &path)
{
    return path.startsWith(QStringLiteral("file://")) ? QUrl(path).toLocalFile() : path;
}

// Dove finisce il contenuto (contentW x contentH, gia' dritto) in una tela
// canvasW x canvasH: «adatta» × zoom, centro spostato di offset (frazioni della tela).
struct Placement {
    double left, top, width, height, scale;
};

Placement placeContent(double contentW, double contentH, double canvasW, double canvasH,
                       double zoom, double offsetX, double offsetY)
{
    Placement p;
    const double fit = qMin(canvasW / contentW, canvasH / contentH);
    p.scale = fit * qBound(0.2, zoom, 8.0);
    p.width = contentW * p.scale;
    p.height = contentH * p.scale;
    const double cx = canvasW * (0.5 + offsetX);
    const double cy = canvasH * (0.5 + offsetY);
    p.left = cx - p.width / 2.0;
    p.top = cy - p.height / 2.0;
    return p;
}

QString colorParam(const QVariantMap &params, const QString &key, const QString &fallback)
{
    const QColor c(params.value(key).toString());
    return c.isValid() ? c.name() : fallback;
}

int evenDown(double v)
{
    const int i = static_cast<int>(qFloor(v));
    return qMax(2, i - (i % 2));
}

} // namespace

void VideoTranscoder::requestStoryFrame(const QString &inputPath, double timeS, int maxSide)
{
    m_frameInput = localPathOf(inputPath);
    m_frameTime = qMax(0.0, timeS);
    m_frameMaxSide = maxSide > 0 ? maxSide : 720;
    m_framePending = true;
    if (!m_frameProc || m_frameProc->state() == QProcess::NotRunning) {
        startStoryFrame();
    }
}

void VideoTranscoder::startStoryFrame()
{
    if (!m_framePending) {
        return;
    }
    m_framePending = false;
    if (!available() || !QFileInfo::exists(m_frameInput)) {
        emit storyFrameFailed(m_frameTime);
        return;
    }
    const QString cacheDir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    QDir().mkpath(cacheDir);
    // Un file per richiesta: il QML deve vedere cambiare l'url per ricaricare.
    // Il fotogramma consegnato per ultimo resta: la tela lo mostra ancora finche'
    // non arriva il nuovo (cancellarlo qui dava «QML Image: Cannot open», 21/12).
    m_frameOutput = cacheDir + QStringLiteral("/rt_storyframe_")
                    + QString::number(QDateTime::currentMSecsSinceEpoch()) + QStringLiteral(".jpg");
    m_frameRunningTime = m_frameTime;

    // -ss prima di -i: ricerca veloce sul fotogramma chiave, poi decodifica fino
    // all'istante esatto. Scala mantenendo le proporzioni (lato lungo <= maxSide).
    QStringList args;
    args << QStringLiteral("-y") << QStringLiteral("-hide_banner")
         << QStringLiteral("-nostdin") << QStringLiteral("-nostats")
         << QStringLiteral("-loglevel") << QStringLiteral("error")
         << QStringLiteral("-ss") << QString::number(m_frameTime, 'f', 3)
         << QStringLiteral("-i") << m_frameInput
         << QStringLiteral("-frames:v") << QStringLiteral("1")
         << QStringLiteral("-an")
         << QStringLiteral("-vf")
         << QStringLiteral("scale=%1:%1:force_original_aspect_ratio=decrease").arg(m_frameMaxSide)
         << QStringLiteral("-q:v") << QStringLiteral("3")
         << QStringLiteral("-f") << QStringLiteral("image2") << m_frameOutput;

    if (!m_frameProc) {
        m_frameProc = new QProcess(this);
        connect(m_frameProc, SIGNAL(finished(int,QProcess::ExitStatus)),
                this, SLOT(onStoryFrameFinished(int,QProcess::ExitStatus)));
    }
    m_frameProc->start(FFMPEG_BIN, args);
}

void VideoTranscoder::onStoryFrameFinished(int exitCode, QProcess::ExitStatus status)
{
    const QFileInfo fi(m_frameOutput);
    if (status == QProcess::NormalExit && exitCode == 0 && fi.exists() && fi.size() > 0) {
        const QString previous = m_frameShown;
        m_frameShown = m_frameOutput;
        emit storyFrameReady(m_frameOutput, m_frameRunningTime);
        // Il QML ora punta al nuovo: il vecchio si puo' togliere.
        if (!previous.isEmpty() && previous != m_frameShown) {
            QFile::remove(previous);
        }
    } else {
        QFile::remove(m_frameOutput);
        emit storyFrameFailed(m_frameRunningTime);
    }
    // Arrivata un'altra richiesta nel frattempo: si serve l'ultima.
    if (m_framePending) {
        startStoryFrame();
    }
}

QVariantList VideoTranscoder::storyGradientColors(const QString &imagePath, int rotationDegrees) const
{
    QVariantList result;
    QImageReader reader(localPathOf(imagePath));
    reader.setAutoTransform(true);
    QImage img = reader.read();
    if (img.isNull()) {
        return result;
    }
    const int rot = ((rotationDegrees % 360) + 360) % 360;
    if (rot != 0) {
        QTransform t;
        t.rotate(rot);
        img = img.transformed(t);
    }
    // Media del quarto alto e del quarto basso, su una copia piccola: come lo
    // sfondo di Telegram Android, che continua i colori del bordo della foto.
    const QImage small = img.scaled(32, 32, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
                            .convertToFormat(QImage::Format_RGB32);
    for (int band = 0; band < 2; ++band) {
        double r = 0, g = 0, b = 0;
        int n = 0;
        const int y0 = band == 0 ? 0 : 24;
        for (int y = y0; y < y0 + 8; ++y) {
            for (int x = 0; x < 32; ++x) {
                const QRgb px = small.pixel(x, y);
                r += qRed(px); g += qGreen(px); b += qBlue(px);
                ++n;
            }
        }
        QColor c(qRound(r / n), qRound(g / n), qRound(b / n));
        // Un filo piu' scuro e saturo: il contenuto deve staccarsi dallo sfondo.
        int h, sat, v;
        c.getHsv(&h, &sat, &v);
        c.setHsv(h, qMin(255, qRound(sat * 1.15)), qRound(v * 0.85));
        result << c.name();
    }
    return result;
}

QString VideoTranscoder::composePhotoStory(const QVariantMap &params) const
{
    const QString in = localPathOf(params.value(QStringLiteral("path")).toString());
    QImageReader reader(in);
    reader.setAutoTransform(true);
    QImage img = reader.read();
    if (img.isNull()) {
        qWarning() << "composePhotoStory: cannot load" << in << reader.errorString();
        return QString();
    }
    const int rot = ((params.value(QStringLiteral("rotation")).toInt() % 360) + 360) % 360;
    if (rot != 0) {
        QTransform t;
        t.rotate(rot);
        img = img.transformed(t, Qt::SmoothTransformation);
    }

    const int W = 1080, H = 1920;
    QImage canvas(W, H, QImage::Format_RGB32);
    canvas.fill(Qt::black);
    QPainter painter(&canvas);
    painter.setRenderHint(QPainter::SmoothPixmapTransform, true);
    painter.setRenderHint(QPainter::Antialiasing, true);

    if (params.value(QStringLiteral("background")).toString() == QLatin1String("blur")) {
        // Sfocato: il contenuto a tutta tela, rimpicciolito e reingrandito a due
        // passi (sfocatura morbida senza blocchi), un po' scurito.
        const QImage cover = img.scaled(W, H, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
        const QImage coverCrop = cover.copy((cover.width() - W) / 2, (cover.height() - H) / 2, W, H);
        const QImage tiny = coverCrop.scaled(W / 40, H / 40, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        const QImage mid = tiny.scaled(W / 8, H / 8, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        painter.drawImage(QRect(0, 0, W, H), mid);
        painter.fillRect(QRect(0, 0, W, H), QColor(0, 0, 0, 60));
    } else {
        QLinearGradient grad(0, 0, 0, H);
        grad.setColorAt(0.0, QColor(colorParam(params, QStringLiteral("colorTop"), QStringLiteral("#202020"))));
        grad.setColorAt(1.0, QColor(colorParam(params, QStringLiteral("colorBottom"), QStringLiteral("#000000"))));
        painter.fillRect(QRect(0, 0, W, H), grad);
    }

    const Placement pl = placeContent(img.width(), img.height(), W, H,
                                      params.value(QStringLiteral("zoom"), 1.0).toDouble(),
                                      params.value(QStringLiteral("offsetX")).toDouble(),
                                      params.value(QStringLiteral("offsetY")).toDouble());
    painter.drawImage(QRectF(pl.left, pl.top, pl.width, pl.height), img);
    painter.end();

    const QString outDir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    QDir().mkpath(outDir);
    const QString outPath = outDir + QStringLiteral("/story_canvas_")
            + QString::number(QDateTime::currentMSecsSinceEpoch()) + QStringLiteral(".jpg");
    if (!canvas.save(outPath, "JPG", 92)) {
        qWarning() << "composePhotoStory: save failed" << outPath;
        return QString();
    }
    return outPath;
}

void VideoTranscoder::composeVideoStory(const QVariantMap &params)
{
    if (m_proc && m_proc->state() != QProcess::NotRunning) {
        emit error(tr("A video conversion is already in progress."));
        return;
    }
    if (!available()) {
        emit error(tr("Video converter not available."));
        return;
    }
    const QString in = localPathOf(params.value(QStringLiteral("path")).toString());
    if (!QFileInfo::exists(in)) {
        emit error(tr("Source video not found."));
        return;
    }
    const double contentW = params.value(QStringLiteral("width")).toDouble();
    const double contentH = params.value(QStringLiteral("height")).toDouble();
    if (contentW <= 0 || contentH <= 0) {
        emit error(tr("Video conversion failed."));
        return;
    }
    const double start = qMax(0.0, params.value(QStringLiteral("start")).toDouble());
    const double end = params.value(QStringLiteral("end")).toDouble();
    const double duration = end > start ? end - start : 0.0;
    double fps = params.value(QStringLiteral("fps"), 30.0).toDouble();
    if (fps < 1.0 || fps > 60.0) {
        fps = 30.0;
    }
    const bool mute = params.value(QStringLiteral("mute")).toBool();
    const bool blur = params.value(QStringLiteral("background")).toString() == QLatin1String("blur");

    m_durationSec = duration;
    m_cancelled = false;
    m_stderrTail.clear();
    if (!m_outputPath.isEmpty()) {
        QFile::remove(m_outputPath);
    }
    const QString tmpDir = QStandardPaths::writableLocation(QStandardPaths::TempLocation);
    m_outputPath = tmpDir + QStringLiteral("/rt_story_")
                   + QString::number(QDateTime::currentMSecsSinceEpoch())
                   + QStringLiteral(".mp4");

    // ── Catena dei filtri ──
    // ffmpeg raddrizza da solo col tag del contenitore; qui si aggiunge la
    // rotazione dell'utente. Poi: ritaglio della SOLA parte visibile del contenuto
    // (zoom e spostamento possono farlo uscire dalla tela: scalare l'intero video
    // ingrandito costerebbe molto di piu'), scala, e sovrapposizione sullo sfondo.
    const int W = 720, H = 1280;
    QStringList pre;
    const int rot = ((params.value(QStringLiteral("rotation")).toInt() % 360) + 360) % 360;
    if (rot == 90) {
        pre << QStringLiteral("transpose=1");
    } else if (rot == 180) {
        pre << QStringLiteral("hflip") << QStringLiteral("vflip");
    } else if (rot == 270) {
        pre << QStringLiteral("transpose=2");
    }

    const Placement pl = placeContent(contentW, contentH, W, H,
                                      params.value(QStringLiteral("zoom"), 1.0).toDouble(),
                                      params.value(QStringLiteral("offsetX")).toDouble(),
                                      params.value(QStringLiteral("offsetY")).toDouble());
    const double vx0 = qMax(0.0, pl.left), vy0 = qMax(0.0, pl.top);
    const double vx1 = qMin<double>(W, pl.left + pl.width), vy1 = qMin<double>(H, pl.top + pl.height);
    const bool visible = vx1 - vx0 >= 2 && vy1 - vy0 >= 2;

    QString graph;
    const QString head = pre.isEmpty() ? QStringLiteral("[0:v]") : QStringLiteral("[0:v]") + pre.join(',') + QStringLiteral(",");
    // Contenuto tutto fuori dalla tela: niente ramo del contenuto (un'uscita di
    // filtro lasciata scollegata e' un errore, e nullsink non e' nel nostro ffmpeg).
    const QString blurChain = QStringLiteral("scale=144:256:force_original_aspect_ratio=increase,crop=144:256,"
                                             "boxblur=6:2,scale=%1:%2,setsar=1[bg];").arg(W).arg(H);
    if (blur) {
        graph += visible ? head + QStringLiteral("split[src][bgsrc];[bgsrc]") + blurChain
                         : head + blurChain;
    } else {
        // Sfumatura generata piccola e ingrandita: identica, e costa meno del
        // video stesso (a piena risoluzione raddoppiava il tempo di conversione).
        const QString c0 = colorParam(params, QStringLiteral("colorTop"), QStringLiteral("#202020")).mid(1);
        const QString c1 = colorParam(params, QStringLiteral("colorBottom"), QStringLiteral("#000000")).mid(1);
        graph += QStringLiteral("gradients=s=36x64:c0=0x%1:c1=0x%2:x0=18:y0=0:x1=18:y1=64:speed=0:r=%3,"
                                "scale=%4:%5,setsar=1[bg];")
                     .arg(c0, c1, QString::number(fps, 'f', 3)).arg(W).arg(H);
        if (visible) {
            graph += head + QStringLiteral("null[src];");
        }
    }
    if (visible) {
        // Parte visibile in coordinate del contenuto (dopo la rotazione).
        const double sx = (vx0 - pl.left) / pl.scale, sy = (vy0 - pl.top) / pl.scale;
        const double sw = (vx1 - vx0) / pl.scale, sh = (vy1 - vy0) / pl.scale;
        const int outW = evenDown(vx1 - vx0), outH = evenDown(vy1 - vy0);
        graph += QStringLiteral("[src]crop=%1:%2:%3:%4,scale=%5:%6,setsar=1[fg];")
                     .arg(evenDown(sw)).arg(evenDown(sh))
                     .arg(qFloor(sx)).arg(qFloor(sy))
                     .arg(outW).arg(outH);
        graph += QStringLiteral("[bg][fg]overlay=%1:%2:shortest=1,format=yuv420p[v]")
                     .arg(qRound(vx0)).arg(qRound(vy0));
    } else {
        // Con la sola sfumatura la durata la fissa -t (la sorgente e' infinita).
        graph += QStringLiteral("[bg]format=yuv420p[v]");
    }

    QStringList args;
    args << QStringLiteral("-y") << QStringLiteral("-hide_banner")
         << QStringLiteral("-nostdin") << QStringLiteral("-nostats");
    if (start > 0.0) {
        args << QStringLiteral("-ss") << QString::number(start, 'f', 3);
    }
    args << QStringLiteral("-i") << in;
    if (duration > 0.0) {
        args << QStringLiteral("-t") << QString::number(duration, 'f', 3);
    }
    args << QStringLiteral("-filter_complex") << graph
         << QStringLiteral("-map") << QStringLiteral("[v]");
    if (mute) {
        args << QStringLiteral("-an");
    } else {
        args << QStringLiteral("-map") << QStringLiteral("0:a?")
             << QStringLiteral("-c:a") << QStringLiteral("aac")
             << QStringLiteral("-b:a") << QStringLiteral("128k");
    }
    args << QStringLiteral("-c:v") << QStringLiteral("libx264")
         << QStringLiteral("-profile:v") << QStringLiteral("high")
         << QStringLiteral("-pix_fmt") << QStringLiteral("yuv420p")
         << QStringLiteral("-preset") << QStringLiteral("veryfast")
         << QStringLiteral("-crf") << QStringLiteral("23")
         << QStringLiteral("-r") << QString::number(fps, 'f', 3)
         << QStringLiteral("-movflags") << QStringLiteral("+faststart")
         << QStringLiteral("-progress") << QStringLiteral("pipe:1")
         << m_outputPath;
    qWarning() << "composeVideoStory:" << graph;
    startStoryProcess(args);
}
