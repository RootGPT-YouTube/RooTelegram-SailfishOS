/*
    Copyright (C) 2026 RootGPT

    This file is part of RooTelegram.

    RooTelegram is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.
*/
#ifndef VIDEOTRANSCODER_H
#define VIDEOTRANSCODER_H

#include <QObject>
#include <QProcess>
#include <QString>
#include <QVariantMap>
#include <QSet>

// Conversioni video col binario ffmpeg bundlato. Per le storie (portrait-only,
// e TDLib non transcodifica) compone la «tela» 9:16 come Telegram Android: il
// contenuto intero o ingrandito/spostato dall'utente, su uno sfondo sfumato coi
// colori dominanti o sfocato, con taglio e audio a scelta (dal 21/12/2026).
class VideoTranscoder : public QObject
{
    Q_OBJECT
public:
    explicit VideoTranscoder(QObject *parent = nullptr);
    ~VideoTranscoder() override;

    // Path del binario ffmpeg bundlato e se è eseguibile.
    Q_INVOKABLE QString ffmpegPath() const;
    Q_INVOKABLE bool available() const;

    // Sonda SINCRONA dei metadati video via ffmpeg (`-i`, nessun output): legge
    // dallo stderr durata/risoluzione/rotazione. Sostituisce il probe QtMultimedia,
    // che apriva il decoder HW (msm_vidc) e ne bloccava il teardown → ANR nella
    // compose. La MINIATURA dell'anteprima la fa il thumbnailer di sistema lato QML
    // (Nemo.Thumbnailer), perché l'ffmpeg bundlato non ha encoder immagine.
    // Ritorna { durationS:double, width:int, height:int, rotation:int, fps:double }.
    Q_INVOKABLE QVariantMap probeVideo(const QString &inputPath);

    // Estrae SINCRONO il primo frame del video come JPEG (per l'anteprima da
    // allegare all'invio: il server Telegram NON genera thumbnail per i video
    // caricati senza). ffmpeg autoruota già col tag del contenitore, quindi
    // outWidth/outHeight vanno passati nelle dimensioni di VISUALIZZAZIONE.
    // Richiede l'encoder mjpeg + muxer image2 nel binario ffmpeg bundlato.
    // Ritorna il path del JPEG (nella cache) o stringa vuota se fallisce.
    Q_INVOKABLE QString extractThumbnail(const QString &inputPath, int outWidth = 0, int outHeight = 0);

    // Avvia il transcode per la storia. durationSec serve per calcolare la %.
    // userRotation (0/90/180/270, orari) è la rotazione manuale dell'utente: ffmpeg
    // applica già da solo l'autorotate del tag MP4, qui aggiungiamo SOLO il delta
    // chiesto dal pulsante "ruota". doCrop = il frame FINALE (post-rotazioni) è
    // landscape e va center-croppato a 9:16; se false si ruota soltanto (niente
    // scale forzato, così un portrait non viene deformato).
    // Emette progress() durante, poi finished(outputPath) o error().
    Q_INVOKABLE void cropToVerticalStory(const QString &inputPath, double durationSec,
                                         int userRotation = 0, bool doCrop = true);

    // ── Tela 9:16 delle storie ──────────────────────────────────────────────
    // Geometria comune a foto e video, in frazioni della tela: il contenuto (gia'
    // dritto: EXIF/tag del contenitore + rotazione dell'utente) e' scalato di
    // zoom × «adatta» (1 = intero dentro la tela) e il suo centro sta in
    // (0.5 + offsetX, 0.5 + offsetY) della tela. Lo sfondo e' «gradient»
    // (colorTop → colorBottom) o «blur» (il contenuto stesso, sfocato, a tutta tela).
    //
    // Fotogramma ASINCRONO all'istante timeS, lato lungo <= maxSide, gia' dritto
    // secondo il tag del contenitore (la rotazione dell'utente la applica il QML).
    // Emette storyFrameReady(path, timeS) o storyFrameFailed(timeS). Se ne arriva
    // un altro mentre uno e' in corso, vale l'ultimo.
    Q_INVOKABLE void requestStoryFrame(const QString &inputPath, double timeS, int maxSide = 720);
    // Due colori dominanti ["#rrggbb" in alto, "#rrggbb" in basso] di un'immagine
    // (foto o fotogramma), dopo EXIF e rotationDegrees: lo sfondo sfumato.
    Q_INVOKABLE QVariantList storyGradientColors(const QString &imagePath, int rotationDegrees = 0) const;
    // Foto: compone SINCRONO la tela 1080x1920 in JPEG (cache). Parametri:
    // path, rotation, background, colorTop, colorBottom, zoom, offsetX, offsetY.
    // Ritorna il path del JPEG, o stringa vuota se fallisce.
    Q_INVOKABLE QString composePhotoStory(const QVariantMap &params) const;
    // Video: compone ASINCRONO la tela 720x1280 H.264 (progress/finished/error come
    // sopra). Parametri: path, width, height (dimensioni DRITTE, dopo il tag e la
    // rotazione dell'utente), rotation, fps, start, end (secondi), mute, background,
    // colorTop, colorBottom, zoom, offsetX, offsetY.
    Q_INVOKABLE void composeVideoStory(const QVariantMap &params);
    Q_INVOKABLE void cancel();

    // Path di cache della GIF derivata da un'animazione (per uniqueId del file
    // TDLib). Usato dal QML per sapere se la conversione è già stata fatta.
    Q_INVOKABLE QString gifCachePath(const QString &uniqueId) const;
    // Converte ASINCRONO un MP4/animazione in GIF animata (cache), così la si
    // riproduce con AnimatedImage evitando il decoder GStreamer che tronca la coda
    // all'EOS (B-frame reorder non flushato su gst-droid). Più conversioni possono
    // girare in parallelo (un QProcess per richiesta). Emette gifConversionReady /
    // gifConversionFailed con lo stesso uniqueId.
    Q_INVOKABLE void requestGifConversion(const QString &inputPath, const QString &uniqueId);
    // Videomessaggio: ritaglia ASINCRONO il video al centro in un quadrato 384x384
    // (formato dei client ufficiali), massimo 60 s, con l'anteprima JPEG accanto
    // (videoNoteThumbnailPath). Emette videoNoteReady / videoNoteFailed.
    // rotation (0/90/180/270, orari) si somma a quella gia' scritta nel file.
    Q_INVOKABLE void convertVideoNote(const QString &inputPath, int rotation = 0);
    Q_INVOKABLE QString videoNoteThumbnailPath(const QString &notePath) const { return notePath + QStringLiteral(".jpg"); }

signals:
    void progress(double percent);            // 0..100
    void finished(const QString &outputPath);
    void error(const QString &message);
    void gifConversionReady(const QString &uniqueId, const QString &gifPath);
    void gifConversionFailed(const QString &uniqueId);
    void videoNoteReady(const QString &inputPath, const QString &outputPath);
    void videoNoteFailed(const QString &inputPath);
    void storyFrameReady(const QString &framePath, double timeS);
    void storyFrameFailed(double timeS);

private slots:
    void onReadyReadProgress();
    void onProcessFinished(int exitCode, QProcess::ExitStatus status);
    void onProcessError(QProcess::ProcessError err);
    void onStoryFrameFinished(int exitCode, QProcess::ExitStatus status);

private:
    QProcess *m_proc;
    double m_durationSec;
    QString m_outputPath;
    QByteArray m_stderrTail;
    bool m_cancelled;
    QSet<QString> m_activeGifJobs;   // uniqueId in conversione (dedup)

    // Fotogrammi per l'anteprima della tela: uno alla volta, l'ultimo chiesto vince.
    void startStoryFrame();
    QProcess *m_frameProc;
    QString m_frameInput;
    double m_frameTime;
    int m_frameMaxSide;
    bool m_framePending;
    QString m_frameOutput;
    QString m_frameShown;          // l'ultimo consegnato al QML: non si cancella finche' serve
    double m_frameRunningTime;

    void startStoryProcess(const QStringList &args);
};

#endif // VIDEOTRANSCODER_H
