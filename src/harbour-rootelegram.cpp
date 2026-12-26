/*
    Copyright (C) 2020 Sebastian J. Wolf and other contributors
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

#ifdef QT_QML_DEBUG
#include <QtQuick>
#endif

#include <sailfishapp.h>
#include <QScopedPointer>
#include <QQuickView>
#include <QtQml>
#include <QQmlContext>
#include <QQmlEngine>
#include <QGuiApplication>
#include <QLoggingCategory>
#include <QSysInfo>
#include <QSettings>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QDBusInterface>
#include <QDBusReply>
#include <QDBusMessage>
#include <QDBusError>
#include <QDBusConnectionInterface>
#include <QSortFilterProxyModel>
#include <QTimer>
#include <QPixmapCache>
#include <QFontDatabase>
#include <qpa/qplatformfontdatabase.h>
#include <functional>
#include <malloc.h>

#include "appsettings.h"
#include "debuglog.h"
#include "debuglogjs.h"
#include "tdlibfile.h"
#include "tdlibwrapper.h"
#include "chatpermissionfiltermodel.h"
#include "chatlistmodel.h"
#include "archivedchatsmodel.h"
#include "chatmodel.h"
#include "chatfoldersmodel.h"
#include "namedaction.h"
#include "notificationmanager.h"
#include "mceinterface.h"
#include "dbusadaptor.h"
#include "dbusinterface.h"
#include "processlauncher.h"
#include "stickermanager.h"
#include "textfiltermodel.h"
#include "qrimageprovider.h"
#include "boolfiltermodel.h"
#include "longpressarea.h"
#include "tgsplugin.h"
#include "composerformatter.h"
#include "rootelegramutils.h"
#include "livelocationmanager.h"
#include "knownusersmodel.h"
#include "contactsmodel.h"
#include "storiesmodel.h"
#include "videotranscoder.h"
#include "unifiedpushmanager.h"
#ifdef RT_VOICE_CALLS
#include "callmanager.h"
#include "cameracaptureprobe.h"
#endif

// The default filter can be overridden by QT_LOGGING_RULES envinronment variable, e.g.
// QT_LOGGING_RULES="rootelegram.*=true" harbour-rootelegram
#if defined (QT_DEBUG) || defined(DEBUG)
#  define DEFAULT_LOG_FILTER "rootelegram.*=true"
#else
#  define DEFAULT_LOG_FILTER "rootelegram.*=false"
#endif

Q_IMPORT_PLUGIN(TgsIOPlugin)

void migrateSettings() {
    const QStringList sailfishOSVersion = QSysInfo::productVersion().split(".");
    int sailfishOSMajorVersion = sailfishOSVersion.value(0).toInt();
    int sailfishOSMinorVersion = sailfishOSVersion.value(1).toInt();
    if ((sailfishOSMajorVersion == 4 && sailfishOSMinorVersion >= 4) || sailfishOSMajorVersion > 4) {
        LOG("Checking if we need to migrate settings...");
        QSettings settings(QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + "/com.github.RootGPT_YouTube/rootelegram/settings.conf", QSettings::NativeFormat);
        if (settings.contains("migrated")) {
            return;
        }
        QSettings oldSettings(QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + "/harbour-rootelegram/settings.conf", QSettings::NativeFormat);
        const QStringList oldKeys = oldSettings.allKeys();
        if (oldKeys.isEmpty()) {
            return;
        }
        LOG("SailfishOS >= 4.4 and old configuration file detected, migrating settings to new location...");
        for (const QString &key : oldKeys) {
            settings.setValue(key, oldSettings.value(key));
        }

        QDir oldDataLocation(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + "/harbour-rootelegram/harbour-rootelegram");
        LOG("Old data directory: " + oldDataLocation.path());
        if (oldDataLocation.exists()) {
            LOG("Old data files detected, migrating files to new location...");
            const int oldDataPathLength = oldDataLocation.absolutePath().length();
            QString dataLocationPath = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
            QDir dataLocation(dataLocationPath);
            QDirIterator oldDataIterator(oldDataLocation, QDirIterator::Subdirectories);
            while (oldDataIterator.hasNext()) {
                oldDataIterator.next();
                QFileInfo currentFileInfo = oldDataIterator.fileInfo();
                if (!currentFileInfo.isHidden()) {
                    const QString subPath = currentFileInfo.absoluteFilePath().mid(oldDataPathLength);
                    const QString targetPath = dataLocationPath + subPath;
                    if (currentFileInfo.isDir()) {
                        LOG("Creating new directory " + targetPath);
                        dataLocation.mkpath(targetPath);
                    } else if(currentFileInfo.isFile()) {
                        LOG("Copying file to " + targetPath);
                        QFile::copy(currentFileInfo.absoluteFilePath(), targetPath);
                    }
                }
            }
        }

        settings.setValue("migrated", true);
    }
}

bool activateRunningInstance()
{
    QDBusConnection sessionBusConnection = QDBusConnection::sessionBus();
    if (!sessionBusConnection.isConnected()) {
        return false;
    }
    // Si chiede solo a un'istanza gia' viva: senza setAutoStartService(false) il bus avviava
    // il servizio e aspettava lui. Sul Jolla Phone quell'avvio non arrivava mai, e con due
    // chiamate da 25 s la finestra compariva dopo 50 s (journal di un utente, 02/11/2026).
    static const int ACTIVATION_TIMEOUT_MS = 8000;
    const auto callRunningInstance = [&sessionBusConnection](const QString &path, const QString &interface, const QString &method, const QVariantList &arguments) -> QDBusMessage {
        QDBusMessage request = QDBusMessage::createMethodCall(INTERFACE_NAME, path, interface, method);
        request.setArguments(arguments);
        request.setAutoStartService(false);
        return sessionBusConnection.call(request, QDBus::Block, ACTIVATION_TIMEOUT_MS);
    };

    const QDBusMessage legacyReply = callRunningInstance(PATH_NAME, INTERFACE_NAME, "activateApp", QVariantList());
    if (legacyReply.type() == QDBusMessage::ReplyMessage) {
        return true;
    }
    const QDBusError legacyError(legacyReply);
    // Senza avvio automatico il bus risponde NameHasNoOwner, che QDBusError non ha fra i suoi tipi.
    if (legacyError.type() == QDBusError::ServiceUnknown || legacyError.name() == QLatin1String("org.freedesktop.DBus.Error.NameHasNoOwner")) {
        return false;
    }
    // Il nome ha un proprietario che non risponde: proseguire aprirebbe una seconda TDLib
    // sullo stesso database, quindi si esce come se la richiesta fosse stata inoltrata.
    if (legacyError.type() == QDBusError::NoReply || legacyError.type() == QDBusError::Timeout) {
        qWarning() << "[AVVIO] l'istanza gia' attiva non risponde:" << legacyError.message();
        return true;
    }

    QVariantList activateArguments;
    activateArguments << QVariant::fromValue(QVariantMap());
    const QDBusMessage freedesktopReply = callRunningInstance(APPLICATION_PATH_NAME, "org.freedesktop.Application", "Activate", activateArguments);
    if (freedesktopReply.type() == QDBusMessage::ReplyMessage) {
        return true;
    }
    qWarning() << "[AVVIO] attivazione non riuscita:" << legacyError.message() << "/" << QDBusError(freedesktopReply).message();
    const QDBusConnectionInterface *busInterface = sessionBusConnection.interface();
    return busInterface && busInterface->isServiceRegistered(INTERFACE_NAME);
}

// [4.1] Qt 5.6 usa un font di ripiego per un alfabeto solo se fontconfig gli ha
// dato la «lingua» che Qt associa a quel sistema di scrittura
// (QFontEngineMulti::loadEngine -> findFont(request, m_script) -> match(), che
// scarta le famiglie senza quel sistema). Per tre dei nostri Noto non succede:
//  - Runic: Qt vuole la lingua "non", che fontconfig non ha => il font risulta
//    solo «Symbol» e le rune restano invisibili (il caso segnalato);
//  - Oriya: c'e' la lingua "or", ma Qt pretende la capability "otlayout:orya" e
//    il font ha la nuova "ory2";
//  - Thaana: Qt vuole "div" (fontconfig dice "dv"); qui pero' non basta: il font
//    non ha la tabella GSUB, che Qt 5.6 esige per il thaana. Lo registriamo lo
//    stesso, non fa danni, e servira' se un giorno il font ne avra' una.
// Una regola fontconfig (lingua aggiunta in scansione) non funziona: le lingue
// sconosciute a fontconfig si perdono nella sua cache, e i font aggiunti a
// fontconfig fuori da Qt spariscono quando Qt lo reinizializza (provato il
// 27/11 sul POCO). Resta dichiarare a Qt il sistema di scrittura a mano, con la
// stessa registrazione che fa lui (QPA). Il database va popolato PRIMA: se lo
// trovasse gia' non vuoto, initializeDb non leggerebbe piu' i font di sistema.
struct NotoFontFile { QString fileName; int indexValue; }; // = FontFile di Qt 5.6 (qbasicfontdatabase_p.h), letto da QFontconfigDatabase::fontEngine
static int registerNotoWritingSystems(const QDir &fontDir)
{
    struct Entry { const char *file; const char *family; QFontDatabase::WritingSystem writingSystem; };
    static const Entry entries[] = {
        { "NotoSansRunic-Regular.ttf",  "Noto Sans Runic",  QFontDatabase::Runic },
        { "NotoSansOriya-Regular.ttf",  "Noto Sans Oriya",  QFontDatabase::Oriya },
        { "NotoSansThaana-Regular.ttf", "Noto Sans Thaana", QFontDatabase::Thaana },
    };
    QFontDatabase().families();
    int registered = 0;
    for (const Entry &entry : entries) {
        const QString path = fontDir.filePath(QString::fromLatin1(entry.file));
        if (!QFile::exists(path)) {
            continue;
        }
        QSupportedWritingSystems writingSystems;
        writingSystems.setSupported(entry.writingSystem);
        QPlatformFontDatabase::registerFont(QString::fromLatin1(entry.family), QStringLiteral("Regular"), QString(),
                                            QFont::Normal, QFont::StyleNormal, QFont::Unstretched,
                                            true, true, 0, false, writingSystems,
                                            new NotoFontFile{ path, 0 });
        registered++;
    }
    return registered;
}

int main(int argc, char *argv[])
{
    QLoggingCategory::setFilterRules(DEFAULT_LOG_FILTER);

    // RAM: TDLib è pesantemente multi-thread e glibc crea fino a 8×n_core arene
    // malloc da 64 MB ciascuna; su sessioni lunghe questo overhead/frammentazione
    // fa salire la RSS (ratchet verso ~1 GB). Limitiamo le arene a 2: i thread
    // condividono meno arene, l'overhead crolla con impatto trascurabile sulle
    // performance. Va chiamato prima che vengano creati i thread (qui, all'avvio).
    mallopt(M_ARENA_MAX, 2);

    // Decoder GStreamer software forzati (rank MAX → playbin li preferisce all'HW).
    // Va settato prima che QtMultimedia faccia gst_init (qui, prima dell'app).
    //
    // - vp9dec: lo sticker WEBM (VP9) sul decoder hardware msm_vidc (v4l2 vp9d) si
    //   incastra dopo ripetuti open/close del pipeline e porta giù l'app (vedi
    //   project_gif_loop_unsupported).
    // - avdec_h264: le STORIE video ri-codificate da Telegram lato server escono con
    //   una struttura di timestamp (es. tbr 120) che il decoder H.264 hardware del
    //   device rifiuta con "not-negotiated (-4) / Internal data stream error" → il
    //   visore mostra solo i primi secondi poi nero (gli stessi file si vedono sui
    //   client ufficiali). Riprodotto on-device: HW fallisce, avdec_h264 software le
    //   riproduce intere. Forzando il software l'H.264 via playbin (visore storie +
    //   video in chat) decodifica in software; le GIF/animazioni NON sono toccate
    //   perché usano il plugin custom DroidCodec, non playbin.
    qputenv("GST_PLUGIN_FEATURE_RANK", QByteArray("vp9dec:MAX,avdec_h264:MAX"));

    QScopedPointer<QGuiApplication> app(SailfishApp::application(argc, argv));
    const QStringList startupArguments = app->arguments();
    const bool daemonMode = startupArguments.contains("--daemon");
    // Avviati da Foghorn per una sveglia push (file
    // org.unifiedpush.Connector.rootelegram.service): la modalita' arriva in una
    // variabile d'ambiente perche' sailjail confronta argv alla lettera con
    // Exec/ExecDBus. Va tolta subito: un execv del riciclo la erediterebbe.
    const bool pushWakeMode = qEnvironmentVariableIsSet(UnifiedPushManager::WAKE_ENVIRONMENT_VARIABLE);
    qunsetenv(UnifiedPushManager::WAKE_ENVIRONMENT_VARIABLE);

    // Limit QPixmapCache: in daemon mode l'app non muore mai e accumulando
    // QPixmap (thumbnail, sticker, profilo) la RSS cresce indefinitamente.
    // Default Qt5 ~10 MB, ma su mobile può salire. Fissiamo 16 MB per tenere
    // un cap predicibile senza penalizzare lo scroll.
    QPixmapCache::setCacheLimit(16384);

    // [4.1] Alfabeti che nessun font di sistema copre (runico, copto, cherokee,
    // etiopico, ...): i font Noto spediti con l'app. Registrati qui entrano nel
    // ripiego di Qt, quindi il testo li usa da solo per i caratteri che Sail Sans
    // Pro non ha. Senza, Qt non disegna NULLA (nemmeno i quadratini): un utente
    // con il nome in rune compariva senza nome e con l'avatar vuoto.
    {
        const QDir fontDir(SailfishApp::pathTo(QStringLiteral("fonts")).toLocalFile());
        const QStringList fontFiles = fontDir.entryList(QStringList() << QStringLiteral("*.ttf"), QDir::Files);
        int loaded = 0;
        for (const QString &fontFile : fontFiles) {
            if (QFontDatabase::addApplicationFont(fontDir.filePath(fontFile)) >= 0) {
                loaded++;
            }
        }
        const int fixed = registerNotoWritingSystems(fontDir);
        qDebug() << "[fonts] caricati" << loaded << "di" << fontFiles.size() << "da" << fontDir.path()
                 << "- sistemi di scrittura dichiarati a mano:" << fixed;
    }

    migrateSettings();

    // Single-instance: sailjail-side. Quando il daemon è già vivo, una nuova
    // invocazione tap-on-icon arriva con cmdline senza --daemon: in quel caso
    // forwardiamo via DBus e usciamo. Quando arriva con --daemon (auto-start
    // o reset sandbox), partiamo come istanza piena.
    // Svegliati dal distributore ma RooTelegram e' gia' acceso (per esempio il
    // demone, con il push appena spento): quell'istanza basta, e una seconda
    // troverebbe il database di TDLib bloccato (visto il 18/10/2026).
    if (pushWakeMode && QDBusConnection::sessionBus().interface()
            && QDBusConnection::sessionBus().interface()->isServiceRegistered(INTERFACE_NAME)) {
        qWarning() << "[UNIFIEDPUSH] sveglia ricevuta ma RooTelegram e' gia' in esecuzione: esco";
        return 0;
    }
    if (!daemonMode && !pushWakeMode && activateRunningInstance()) {
        LOG("Existing RooTelegram daemon found, activation forwarded");
        return 0;
    }

    const char *uri = "WerkWolf.RooTelegram";
    qmlRegisterType<TDLibFile>(uri, 1, 0, "TDLibFile");
    // Il composer della chat usa l'istanza di contesto `composerFormatter`; il
    // composer degli articoli se ne crea una sua, cosi' i due non si rubano il campo.
    qmlRegisterType<ComposerFormatter>(uri, 1, 0, "ComposerFormatter");
    qmlRegisterType<NamedAction>(uri, 1, 0, "NamedAction");
    qmlRegisterType<TextFilterModel>(uri, 1, 0, "TextFilterModel");
    qmlRegisterType<BoolFilterModel>(uri, 1, 0, "BoolFilterModel");
    qmlRegisterType<LongPressArea>(uri, 1, 0, "LongPressArea");
    qmlRegisterType<ChatPermissionFilterModel>(uri, 1, 0, "ChatPermissionFilterModel");
    qmlRegisterSingletonType<DebugLogJS>(uri, 1, 0, "DebugLog", DebugLogJS::createSingleton);
    qmlRegisterUncreatableType<AppSettings>(uri, 1, 0, "AppSettings", QString());
    qmlRegisterUncreatableType<TDLibWrapper>(uri, 1, 0, "TelegramAPI", QString());
    qmlRegisterUncreatableType<RooTelegramUtils>(uri, 1, 0, "RooTelegramUtilities", QString());
    AppSettings *appSettings = new AppSettings(app.data());
    // Il daemon è sempre attivo: l'app resta viva in background tra apertura
    // e chiusura della UI. Il vecchio toggle daemonEnabled è stato rinominato
    // notificationsEnabled e controlla solo la pubblicazione delle notifiche
    // desktop (vedi NotificationManager). Questo elimina i bug del lifecycle
    // toggle ON→OFF→ON e semplifica la semantica per l'utente.
    const bool effectiveDaemonMode = daemonMode;
    app->setQuitOnLastWindowClosed(false);
    // Prima di TDLib e della QML: con UnifiedPush acceso prende subito il nome
    // D-Bus del connettore (il distributore concede 8 s, avvio compreso).
    UnifiedPushManager *unifiedPushManager = new UnifiedPushManager(pushWakeMode, daemonMode, app.data());
    MceInterface *mceInterface = new MceInterface(app.data());
    TDLibWrapper *tdLibWrapper = new TDLibWrapper(appSettings, mceInterface, app.data());
    unifiedPushManager->setTdLibWrapper(tdLibWrapper);
    RooTelegramUtils *rootelegramUtils = new RooTelegramUtils(app.data());
    // Composer WYSIWYG (#4): ponte fra il QTextDocument del campo di scrittura e le
    // entita' Telegram. Non ha stato, e vive quanto l'app.
    ComposerFormatter *composerFormatter = new ComposerFormatter(app.data());
    LiveLocationManager *liveLocationManager = new LiveLocationManager(tdLibWrapper, app.data());

    DBusAdaptor *dBusAdaptor = tdLibWrapper->getDBusAdaptor();

    ChatListModel chatListModel(tdLibWrapper, appSettings);
    chatListModel.setParent(app.data());

    ArchivedChatsModel archivedChatsModel(tdLibWrapper);
    archivedChatsModel.setParent(app.data());

    ChatFoldersModel chatFoldersModel(tdLibWrapper, app.data());

    ChatModel chatModel(tdLibWrapper);
    chatModel.setParent(app.data());

    NotificationManager notificationManager(tdLibWrapper, appSettings, mceInterface, &chatModel);
    notificationManager.setParent(app.data());

    ProcessLauncher processLauncher(app.data());

    StickerManager stickerManager(tdLibWrapper, app.data());

    KnownUsersModel knownUsersModel(tdLibWrapper, app.data());
    QSortFilterProxyModel knownUsersProxyModel(app.data());
    knownUsersProxyModel.setSourceModel(&knownUsersModel);
    knownUsersProxyModel.setFilterRole(KnownUsersModel::RoleFilter);
    knownUsersProxyModel.setFilterCaseSensitivity(Qt::CaseInsensitive);

    ContactsModel contactsModel(tdLibWrapper, app.data());
    QSortFilterProxyModel contactsProxyModel(app.data());
    contactsProxyModel.setSourceModel(&contactsModel);
    contactsProxyModel.setFilterRole(ContactsModel::RoleFilter);
    contactsProxyModel.setFilterCaseSensitivity(Qt::CaseInsensitive);

    StoriesModel storiesModel(tdLibWrapper, app.data());
    // Notifica desktop quando un contatto pubblica una storia nuova (gating e
    // pubblicazione sono dentro NotificationManager::handleNewStory).
    QObject::connect(&storiesModel, &StoriesModel::newStoryPosted,
                     &notificationManager, &NotificationManager::handleNewStory);
    // Notifica desktop quando un proprio messaggio riceve una reaction (gating e
    // pubblicazione sono dentro NotificationManager::handleMessageReaction).
    QObject::connect(tdLibWrapper, &TDLibWrapper::messageUnreadReactionsUpdated,
                     &notificationManager, &NotificationManager::handleMessageReaction);

#ifdef RT_VOICE_CALLS
    // T0 wire-up: il CallManager si aggancia a TDLibWrapper (callUpdated /
    // callSignalingDataReceived) e gestirà tgcalls. Nessun effetto finché
    // l'UI non lo attiva (callBackendAvailable resta false).
    CallManager callManager(tdLibWrapper, mceInterface, appSettings, app.data());
    Q_UNUSED(callManager);
    // V1 videochiamate: sonda di cattura camera, esposta a QML per il test sul
    // device (DebugPage). Standalone, non tocca il path delle chiamate audio.
    CameraCaptureProbe cameraCaptureProbe(app.data());
#endif

    VideoTranscoder videoTranscoder(app.data());

    QQuickView *view = Q_NULLPTR;
    bool replayingDbusSignal = false;

    auto ensureViewLoaded = [&]() {
        if (!view) {
            view = SailfishApp::createView();
            view->QObject::setParent(app.data());
            view->engine()->addImageProvider(QLatin1String("qr"), new QrImageProvider);
            QQmlContext *context = view->rootContext();
            context->setContextProperty("appSettings", appSettings);
            context->setContextProperty("appVersion", QStringLiteral(APP_VERSION));
            context->setContextProperty("tdLibWrapper", tdLibWrapper);
            context->setContextProperty("rootelegramUtils", rootelegramUtils);
            context->setContextProperty("composerFormatter", composerFormatter);
            context->setContextProperty("liveLocationManager", liveLocationManager);
            context->setContextProperty("dBusAdaptor", dBusAdaptor);
            context->setContextProperty("chatListModel", &chatListModel);
            context->setContextProperty("archivedChatsModel", &archivedChatsModel);
            context->setContextProperty("chatFoldersModel", &chatFoldersModel);
            context->setContextProperty("chatModel", &chatModel);
            context->setContextProperty("notificationManager", &notificationManager);
            context->setContextProperty("processLauncher", &processLauncher);
            context->setContextProperty("stickerManager", &stickerManager);
            context->setContextProperty("knownUsersModel", &knownUsersModel);
            context->setContextProperty("knownUsersProxyModel", &knownUsersProxyModel);
            context->setContextProperty("contactsModel", &contactsModel);
            context->setContextProperty("contactsProxyModel", &contactsProxyModel);
            context->setContextProperty("storiesModel", &storiesModel);
            context->setContextProperty("videoTranscoder", &videoTranscoder);
            context->setContextProperty("unifiedPushManager", unifiedPushManager);
            // Disponibilità del backend chiamate vocali (tgcalls+tg_owt): true
            // solo se compilato con CONFIG+=rt_voicecalls (RT_VOICE_CALLS). La UI
            // (ChatInformationTabView) abilita il tasto Chiama in base a questo.
#ifdef RT_VOICE_CALLS
            context->setContextProperty("voiceCallsAvailable", true);
            // Esposto a QML per i controlli in-chiamata (T4): mute microfono.
            context->setContextProperty("callManager", &callManager);
            // V1: sonda cattura camera per il test sul device (DebugPage).
            context->setContextProperty("cameraCaptureProbe", &cameraCaptureProbe);
#else
            context->setContextProperty("voiceCallsAvailable", false);
#endif
            view->setSource(SailfishApp::pathTo("qml/harbour-rootelegram.qml"));
            unifiedPushManager->setView(view);
        }
    };

    auto showAndActivateView = [&]() {
        ensureViewLoaded();
        if (!view->isVisible()) {
            view->show();
        }
        view->raise();
        view->requestActivate();
    };

    auto replaySignalAfterUiBootstrap = [&](const std::function<void()> &replayFunction) {
        replayingDbusSignal = true;
        QTimer::singleShot(0, app.data(), [&, replayFunction]() {
            replayFunction();
            replayingDbusSignal = false;
        });
    };

    QObject::connect(dBusAdaptor, &DBusAdaptor::pleaseActivateApp, app.data(), [&]() {
        if (replayingDbusSignal) {
            return;
        }
        if (!view || !view->isVisible()) {
            showAndActivateView();
            replaySignalAfterUiBootstrap([&]() {
                dBusAdaptor->triggerActivateApp();
            });
        } else {
            // Gia' visibile NON vuol dire gia' davanti: durante una chiamata la
            // schermata di voicecall-ui ci sta sopra, e chi chiede di attivare
            // l'app si aspetta di vederla. Senza questo ramo la richiesta veniva
            // semplicemente ignorata (task 2.9.5 #10, leva 2).
            view->raise();
            view->requestActivate();
        }
    });

    QObject::connect(dBusAdaptor, &DBusAdaptor::pleaseOpenMessage, app.data(), [&](const QString &chatId, const QString &messageId) {
        if (replayingDbusSignal) {
            return;
        }
        if (!view || !view->isVisible()) {
            showAndActivateView();
            replaySignalAfterUiBootstrap([&, chatId, messageId]() {
                dBusAdaptor->triggerOpenMessage(chatId, messageId);
            });
        }
    });

    // RooTundra 14/10/2026: "mark-read" dalla notifica, senza aprire la finestra
    QObject::connect(dBusAdaptor, &DBusAdaptor::pleaseMarkMessageRead, app.data(), [tdLibWrapper](const QString &chatId, const QString &messageId) {
        const qlonglong chat = chatId.toLongLong();
        const qlonglong message = messageId.toLongLong();
        if (chat != 0 && message > 0) {
            tdLibWrapper->viewMessageFromNotification(chat, message);
        }
    });

    QObject::connect(dBusAdaptor, &DBusAdaptor::pleaseOpenUrl, app.data(), [&](const QString &url) {
        if (replayingDbusSignal) {
            return;
        }
        if (!view || !view->isVisible()) {
            showAndActivateView();
            replaySignalAfterUiBootstrap([&, url]() {
                dBusAdaptor->triggerOpenUrl(url);
            });
        }
    });

    if (pushWakeMode) {
        // Niente finestra. La QML (che gestisce anche le chiamate in arrivo) si
        // carica dopo: prima il ciclo degli eventi deve rispondere al distributore.
        QTimer::singleShot(1500, app.data(), [&]() { ensureViewLoaded(); });
    } else if (!effectiveDaemonMode) {
        showAndActivateView();
    } else {
        LOG("Starting RooTelegram in daemon mode");
        ensureViewLoaded();
    }
    return app->exec();
}
