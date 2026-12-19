/*
    Copyright (C) 2020-21 Sebastian J. Wolf and other contributors

    This file is part of RooTelegram.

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

#ifndef FERNSCHREIBERUTILS_H
#define FERNSCHREIBERUTILS_H

#include <QObject>
#include <QAudioRecorder>
#include <QGeoPositionInfo>
#include <QGeoPositionInfoSource>
#include <QNetworkAccessManager>
#include "tdlibwrapper.h"

class RooTelegramUtils : public QObject
{
    Q_OBJECT
public:
    explicit RooTelegramUtils(QObject *parent = nullptr);
    ~RooTelegramUtils();

    enum VoiceNoteRecordingState {
        Unavailable,
        Ready,
        Starting,
        Recording,
        Stopping
    };
    Q_ENUM(VoiceNoteRecordingState)

    static QString getMessageShortText(TDLibWrapper *tdLibWrapper, const QVariantMap &messageContent, const bool isChannel, const qlonglong currentUserId, const QVariantMap &messageSender);
    static QString getUserName(const QVariantMap &userInformation);

    Q_INVOKABLE void startRecordingVoiceNote();
    Q_INVOKABLE void stopRecordingVoiceNote();
    Q_INVOKABLE QString voiceNotePath();
    // Registrazione ripresa: accoda lo spezzone al vocale gia' registrato (che cambia
    // solo se l'unione riesce).
    Q_INVOKABLE bool appendVoiceNote(const QString &path, const QString &segmentPath);
    // 4.1 #5: dove la fotocamera dell'app salva lo scatto da inviare (cache dell'app,
    // mai la home). Toglie gli scatti di sessioni precedenti.
    Q_INVOKABLE QString newCameraCapturePath();
    // Lo stesso per i videomessaggi (VID_*.mp4; quelli gia' ritagliati sono VN_*.mp4).
    Q_INVOKABLE QString newVideoCapturePath();
    // Elimina una registrazione scartata, dopo un attimo: il registratore puo' stare
    // ancora chiudendo il file. Solo dentro le cartelle di lavoro dell'app.
    Q_INVOKABLE void discardRecordingLater(const QString &path);
    // Selfie «come allo specchio»: rovescia orizzontalmente lo scatto, letto gia'
    // raddrizzato (EXIF applicato), e lo riscrive al suo posto. false se non riesce.
    Q_INVOKABLE bool mirrorCameraCapture(const QString &path);
    Q_INVOKABLE VoiceNoteRecordingState getVoiceNoteRecordingState();
    Q_INVOKABLE void startGeoLocationUpdates();
    Q_INVOKABLE void stopGeoLocationUpdates();
    Q_INVOKABLE bool supportsGeoLocation();
    Q_INVOKABLE QString getSailfishOSVersion();
    Q_INVOKABLE void initiateReverseGeocode(double latitude, double longitude);
    // Le storie Telegram sono 9:16: una foto landscape risulta debordante sui client
    // ufficiali. Se l'immagine è più larga che alta, la centriamo su una tela 9:16
    // (piena larghezza, bande nere sopra/sotto) e restituiamo il nuovo file; le
    // immagini portrait/quadrate restano invariate (ritorna il path originale).
    // Onora l'orientamento EXIF in lettura (la fotocamera spesso salva i pixel
    // coricati + un tag di rotazione) e applica un'ulteriore rotazione manuale
    // dell'utente in gradi orari (0/90/180/270) impostata dal pulsante "ruota".
    Q_INVOKABLE QString padImageToVerticalStory(const QString &imagePath, int rotationDegrees = 0);
    // Rotazione (gradi orari 0/90/180/270) che l'EXIF imporrebbe in visualizzazione.
    // Serve all'anteprima QML — che NON onora l'EXIF — per mostrare la foto già
    // raddrizzata, coerente con ciò che padImageToVerticalStory poi pubblica.
    Q_INVOKABLE int imageDisplayRotation(const QString &imagePath);

signals:
    void voiceNoteDurationChanged(qlonglong duration);
    void voiceNoteRecordingStateChanged(VoiceNoteRecordingState state);
    void newPositionInformation(const QVariantMap &positionInformation);
    void newGeocodedAddress(const QString &geocodedAddress);

private slots:
    void handleAudioRecorderStatusChanged(QMediaRecorder::Status status);
    void handleGeoPositionUpdated(const QGeoPositionInfo &info);
    void handleReverseGeocodeFinished();

private:
    QString newCapturePath(const QString &prefix, const QString &suffix);
    QAudioRecorder audioRecorder;
    VoiceNoteRecordingState voiceNoteRecordingState;

    QGeoPositionInfoSource *geoPositionInfoSource;
    QNetworkAccessManager *manager;

    void cleanUp();
    QString getTemporaryDirectoryPath();

};

#endif // FERNSCHREIBERUTILS_H
