/*
    Copyright (C) 2020-22 Sebastian J. Wolf and other contributors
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

#include "tdlibwrapper.h"
#include "tdlibsecrets.h"
#include <algorithm>
#include <climits>
#include <malloc.h>
#include <unistd.h>
#include <fcntl.h>
#include <cerrno>
#include <QTimer>
#include <QDateTime>
#include <QFile>
#include <QVector>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QLocale>
#include <QProcess>
#include <QSysInfo>
#include <QJsonDocument>
#include <QStandardPaths>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusReply>
#include <QGuiApplication>
#include <QWindow>
#include <QRegularExpression>
#include <QRegularExpressionMatch>
#include <QRegularExpressionMatchIterator>

#define DEBUG_MODULE TDLibWrapper
#include "debuglog.h"

#define VERSION_NUMBER(x,y,z) \
    ((((x) & 0x3ff) << 20) | (((y) & 0x3ff) << 10) | ((z) & 0x3ff))

namespace {
    const QString STATUS("status");
    const QString ID("id");
    const QString CHAT_ID("chat_id");
    const QString MESSAGE_ID("message_id");
    const QString TYPE("type");
    const QString LAST_NAME("last_name");
    const QString FIRST_NAME("first_name");
    const QString USERNAME("username");
    const QString USERNAMES("usernames");
    const QString EDITABLE_USERNAME("editable_username");
    const QString THREAD_ID("thread_id");
    const QString VALUE("value");
    const QString CHAT_LIST_TYPE("chat_list_type");
    const QString REPLY_TO_MESSAGE_ID("reply_to_message_id");
    const QString REPLY_TO("reply_to");
    const QString _TYPE("@type");
    const QString _EXTRA("@extra");
    const QString CHAT_LIST_MAIN("chatListMain");
    const QString CHAT_AVAILABLE_REACTIONS("available_reactions");
    const QString PENDING_JOIN_REQUESTS("pending_join_requests");
    const QString CHAT_AVAILABLE_REACTIONS_ALL("chatAvailableReactionsAll");
    const QString CHAT_AVAILABLE_REACTIONS_SOME("chatAvailableReactionsSome");
    const QString REACTIONS("reactions");
    const QString TOTAL_COUNT("total_count");
    const QString USER_IDS("user_ids");
    const QString USER_ID("user_id");
    const QString REACTION_TYPE("reaction_type");
    const QString REACTION_TYPE_EMOJI("reactionTypeEmoji");
    const QString EMOJI("emoji");
    const QString TYPE_MESSAGE_REPLY_TO_MESSAGE("messageReplyToMessage");
    const QString TYPE_INPUT_MESSAGE_REPLY_TO_MESSAGE("inputMessageReplyToMessage");

    QVariantMap buildCallProtocol()
    {
        // Must mirror the versions our bundled tgcalls actually implements
        // (tgcalls::Meta::Versions()), newest first. Advertising versions the
        // runtime cannot instantiate makes TDLib negotiate a protocol we then
        // fail to speak: the call reaches callStateReady and then drops as
        // "disconnected" after ~20s because no compatible instance connects.
        // We cap at 9.0.0 to force the native InstanceV2Impl path (7/8/9)
        // rather than the libwebrtc-based reference impl (10/11).
        // ⛔ L'elenco NON sta piu' qui: sta in TDLibWrapper::supportedCallLibraryVersions(),
        // perche' CallManager deve scegliere DENTRO questo stesso insieme. Vedi il
        // commento qui sopra: il cap a 9.0.0 vale solo se lo applicano ENTRAMBI.
        QVariantList supportedLibraryVersions;
        const QStringList advertised = TDLibWrapper::supportedCallLibraryVersions();
        for (QStringList::const_iterator it = advertised.cbegin(); it != advertised.cend(); ++it) {
            supportedLibraryVersions.append(*it);
        }

        QVariantMap callProtocol;
        callProtocol.insert(_TYPE, "callProtocol");
        callProtocol.insert("udp_p2p", true);
        callProtocol.insert("udp_reflector", true);
        callProtocol.insert("min_layer", 65);
        callProtocol.insert("max_layer", 92);
        callProtocol.insert("library_versions", supportedLibraryVersions);
        return callProtocol;
    }
}

TDLibWrapper::TDLibWrapper(AppSettings *settings, MceInterface *mce, QObject *parent)
    : QObject(parent)
    , tdLibClient(td_json_client_create())
    , manager(new QNetworkAccessManager(this))
    , networkConfigurationManager(new QNetworkConfigurationManager(this))
    , networkNoneTimer(new QTimer(this))
    , networkWaitTimer(new QTimer(this))
    , appSettings(settings)
    , mceInterface(mce)
    , authorizationState(AuthorizationState::Closed)
    , connectionState(ConnectionState::Connecting)
    , versionNumber(0)
    , joinChatRequested(false)
    , isLoggingOut(false)
    , currentMessageThreadId(0)
    , currentChatIsForum(false)
    , pendingForumTopicsChatId(0)
    , pendingScheduledSendDate(0)
{
    LOG("Initializing TD Lib...");

    initializeTDLibReceiver();

    QString tdLibDatabaseDirectoryPath = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + "/tdlib";
    QDir tdLibDatabaseDirectory(tdLibDatabaseDirectoryPath);
    if (!tdLibDatabaseDirectory.exists()) {
        tdLibDatabaseDirectory.mkpath(tdLibDatabaseDirectoryPath);
    }

    this->dbusInterface = new DBusInterface(this);
    if (this->appSettings->getUseOpenWith()) {
        this->initializeOpenWith();
    } else {
        this->removeOpenWith();
    }

    connect(&emojiSearchWorker, SIGNAL(searchCompleted(QString, QVariantList)), this, SLOT(handleEmojiSearchCompleted(QString, QVariantList)));

    connect(this->appSettings, SIGNAL(useOpenWithChanged()), this, SLOT(handleOpenWithChanged()));
    connect(this->appSettings, SIGNAL(storageOptimizerChanged()), this, SLOT(handleStorageOptimizerChanged()));

    connect(networkConfigurationManager, SIGNAL(configurationChanged(QNetworkConfiguration)), this, SLOT(handleNetworkConfigurationChanged(QNetworkConfiguration)));
    // Avvio a freddo (notifica con UnifiedPush): il gestore si popola con configurationAdded
    // e finisce con updateCompleted, senza configurationChanged. Se nel frattempo e' partito
    // "nessuna rete", la rete arrivata dopo non veniva mai detta a TDLib (tester 21/10/2026).
    connect(networkConfigurationManager, SIGNAL(configurationAdded(QNetworkConfiguration)), this, SLOT(handleNetworkConfigurationChanged(QNetworkConfiguration)));
    connect(networkConfigurationManager, SIGNAL(onlineStateChanged(bool)), this, SLOT(recheckNetworkType()));
    connect(networkConfigurationManager, SIGNAL(updateCompleted()), this, SLOT(recheckNetworkType()));
    networkNoneTimer->setSingleShot(true);
    networkNoneTimer->setInterval(5000);
    connect(networkNoneTimer, SIGNAL(timeout()), this, SLOT(confirmNetworkNone()));
    networkWaitTimer->setInterval(5000);
    connect(networkWaitTimer, SIGNAL(timeout()), this, SLOT(recheckNetworkType()));

    this->applyAntiRamOptions();

    // ANTI-RAM Strada C (diagnosi forense 2026-06-12): TDLib accumula PER DESIGN
    // metadata vivi (utenti/supergruppi/FileNode/last_message visti dagli updates)
    // che non evicta mai finché il client non viene chiuso: nel daemon ~16 MB/h a
    // riposo fino a 1.5 GB/24h, e message_unload_delay non basta. L'unico rimedio
    // reale è riciclare il client (close + ricreazione: l'auth persiste nel DB)
    // quando la UI è nascosta da un po', non c'è una chiamata e la RSS supera la
    // soglia. Env override per i test on-device: RT_RECYCLE_RSS_MB,
    // RT_RECYCLE_CHECK_S, RT_RECYCLE_HIDDEN_S.
    this->isRecycling = false;
    this->memoryRecycleEnabled = true;
    this->exitAfterClose = false;
    // Parte come "nascosta": se il daemon nasce headless (--daemon all'avvio del
    // device) la finestra non diventa mai attiva e la QML non chiamerebbe mai
    // setUiVisible. Al primo focus la QML azzera comunque lo stato.
    this->uiHiddenSinceMs = QDateTime::currentMSecsSinceEpoch();
    this->callOngoing = false;
    this->rssBeforeRecycleKb = 0;
    bool envOk = false;
    int thresholdMb = qEnvironmentVariableIntValue("RT_RECYCLE_RSS_MB", &envOk);
    if (!envOk || thresholdMb <= 0) {
        thresholdMb = 350;
    }
    this->recycleRssThresholdKb = (qint64)thresholdMb * 1024;
    int hiddenGraceS = qEnvironmentVariableIntValue("RT_RECYCLE_HIDDEN_S", &envOk);
    if (!envOk || hiddenGraceS <= 0) {
        hiddenGraceS = 300; // 5 min di UI nascosta prima di poter riciclare
    }
    this->recycleHiddenGraceMs = (qint64)hiddenGraceS * 1000;
    int checkS = qEnvironmentVariableIntValue("RT_RECYCLE_CHECK_S", &envOk);
    if (!envOk || checkS <= 0) {
        checkS = 300; // controllo ogni 5 min
    }
    QTimer *recycleTimer = new QTimer(this);
    recycleTimer->setInterval(checkS * 1000);
    connect(recycleTimer, &QTimer::timeout, this, &TDLibWrapper::checkMemoryRecycle);
    // DIAGNOSI 2026-06-13: riabilitato per diagnosticare il freeze post-execv.
    // sailjail-launch (no booster) arriva a Ready → la causa è dentro
    // restartProcess(), non l'assenza di invoker. Cfr project_ram_investigation_2_6_tdlib.
    recycleTimer->start();
    // Stato chiamata: connesso al segnale re-emesso da this (non dal receiver)
    // così la connessione sopravvive alla ricreazione del receiver al riciclo.
    connect(this, SIGNAL(callUpdated(QVariantMap)), this, SLOT(handleCallStateForRecycle(QVariantMap)));
    // Stato dello schermo da MCE: il riciclo via execv si fa solo a schermo
    // spento (crash di lipstick del 29/09, vedi finishRecycleRestart). Se MCE
    // non risponde lo stato resta "sconosciuto" e vale il comportamento di prima.
    this->displayState = -1;
    this->displayChangedMs = 0;
    QDBusConnection::systemBus().connect(QStringLiteral("com.nokia.mce"), QStringLiteral("/com/nokia/mce/signal"),
                                         QStringLiteral("com.nokia.mce.signal"), QStringLiteral("display_status_ind"),
                                         this, SLOT(handleDisplayStatusForRecycle(QString)));
    if (this->mceInterface) {
        QDBusReply<QString> displayReply = this->mceInterface->call(QStringLiteral("get_display_status"));
        if (displayReply.isValid()) {
            this->displayState = (displayReply.value() == QLatin1String("off")) ? 0 : 1;
        }
    }
}

void TDLibWrapper::applyAntiRamOptions()
{
    this->setLogVerbosityLevel();
    this->setOptionInteger("notification_group_count_max", 5);
    // ANTI-RAM (causa principale del consumo crescente): dopo closeChat, TDLib
    // scarica i messaggi di quella chat dalla RAM solo se message_unload_delay è
    // impostato a un valore positivo (e use_message_database è attivo, cosa già
    // vera). Senza, i messaggi caricati restano in heap per tutta la sessione →
    // crescita ~13 MB/min che non torna mai giù (misurato via smaps_rollup). 60s
    // è un default prudente: riapri spesso la stessa chat → ricarica dal DB su disco.
    // Le opzioni sono per-client: vanno riapplicate a ogni riciclo (Strada C).
    this->setOptionInteger("message_unload_delay", 60);
}

TDLibWrapper::~TDLibWrapper()
{
    LOG("Destroying TD Lib...");
    this->tdLibReceiver->setActive(false);
    while (this->tdLibReceiver->isRunning()) {
        QCoreApplication::processEvents(QEventLoop::AllEvents, 1000);
    }
    qDeleteAll(basicGroups.values());
    qDeleteAll(superGroups.values());
    td_json_client_destroy(this->tdLibClient);
}

void TDLibWrapper::initializeTDLibReceiver() {
    this->tdLibReceiver = new TDLibReceiver(this->tdLibClient, this);
    connect(this->tdLibReceiver, SIGNAL(versionDetected(QString)), this, SLOT(handleVersionDetected(QString)));
    connect(this->tdLibReceiver, SIGNAL(authorizationStateChanged(QString, QVariantMap)), this, SLOT(handleAuthorizationStateChanged(QString, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(optionUpdated(QString, QVariant)), this, SLOT(handleOptionUpdated(QString, QVariant)));
    connect(this->tdLibReceiver, SIGNAL(connectionStateChanged(QString)), this, SLOT(handleConnectionStateChanged(QString)));
    connect(this->tdLibReceiver, SIGNAL(userUpdated(QVariantMap)), this, SLOT(handleUserUpdated(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(userStatusUpdated(QString, QVariantMap)), this, SLOT(handleUserStatusUpdated(QString, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(fileUpdated(QVariantMap)), this, SLOT(handleFileUpdated(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(callUpdated(QVariantMap)), this, SIGNAL(callUpdated(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(callSignalingDataReceived(qlonglong, QByteArray)), this, SIGNAL(callSignalingDataReceived(qlonglong, QByteArray)));
    connect(this->tdLibReceiver, SIGNAL(newChatDiscovered(QVariantMap)), this, SLOT(handleNewChatDiscovered(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(unreadMessageCountUpdated(QVariantMap)), this, SLOT(handleUnreadMessageCountUpdated(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(unreadChatCountUpdated(QVariantMap)), this, SLOT(handleUnreadChatCountUpdated(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(chatLastMessageUpdated(QString, QString, QVariantMap)), this, SIGNAL(chatLastMessageUpdated(QString, QString, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(chatOrderUpdated(QString, QString)), this, SIGNAL(chatOrderUpdated(QString, QString)));
    connect(this->tdLibReceiver, SIGNAL(chatFolderPositionUpdated(QString, int, QString, bool)), this, SIGNAL(chatFolderPositionUpdated(QString, int, QString, bool)));
    connect(this->tdLibReceiver, SIGNAL(chatArchivePositionUpdated(qlonglong, QString, bool)), this, SIGNAL(chatArchivePositionUpdated(qlonglong, QString, bool)));
    connect(this->tdLibReceiver, SIGNAL(chatReadInboxUpdated(QString, QString, int)), this, SIGNAL(chatReadInboxUpdated(QString, QString, int)));
    connect(this->tdLibReceiver, SIGNAL(chatActionUpdated(QString, qlonglong, QString)), this, SIGNAL(chatActionUpdated(QString, qlonglong, QString)));
    connect(this->tdLibReceiver, SIGNAL(chatReadOutboxUpdated(QString, QString)), this, SIGNAL(chatReadOutboxUpdated(QString, QString)));
    connect(this->tdLibReceiver, SIGNAL(chatAvailableReactionsUpdated(qlonglong, QVariantMap)), this, SLOT(handleAvailableReactionsUpdated(qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(basicGroupUpdated(qlonglong, QVariantMap)), this, SLOT(handleBasicGroupUpdated(qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(superGroupUpdated(qlonglong, QVariantMap)), this, SLOT(handleSuperGroupUpdated(qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(chatOnlineMemberCountUpdated(QString, int)), this, SIGNAL(chatOnlineMemberCountUpdated(QString, int)));
    connect(this->tdLibReceiver, SIGNAL(messagesReceived(QVariantList, int)), this, SIGNAL(messagesReceived(QVariantList, int)));
    connect(this->tdLibReceiver, SIGNAL(messagesReceivedWithExtra(QVariantList, int, QString)), this, SIGNAL(messagesReceivedWithExtra(QVariantList, int, QString)));
    connect(this->tdLibReceiver, SIGNAL(messagesInChatsFound(QVariantList, int, QString)), this, SIGNAL(messagesInChatsReceived(QVariantList, int, QString)));
    connect(this->tdLibReceiver, SIGNAL(pinnedMessagesFound(qlonglong, qlonglong, QVariantList)), this, SIGNAL(pinnedMessagesReceived(qlonglong, qlonglong, QVariantList)));
    connect(this->tdLibReceiver, SIGNAL(sponsoredMessageReceived(qlonglong, QVariantMap)), this, SLOT(handleSponsoredMessage(qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(messageLinkInfoReceived(QString, QVariantMap, QString)), this, SIGNAL(messageLinkInfoReceived(QString, QVariantMap, QString)));
    connect(this->tdLibReceiver, SIGNAL(chatStatisticsUrlReceived(qlonglong, QString)), this, SIGNAL(chatStatisticsUrlReceived(qlonglong, QString)));
    connect(this->tdLibReceiver, SIGNAL(newMessageReceived(qlonglong, QVariantMap)), this, SIGNAL(newMessageReceived(qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(messageInformation(qlonglong, qlonglong, QVariantMap)), this, SLOT(handleMessageInformation(qlonglong, qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(messageSendSucceeded(qlonglong, qlonglong, QVariantMap)), this, SIGNAL(messageSendSucceeded(qlonglong, qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(activeNotificationsUpdated(QVariantList)), this, SIGNAL(activeNotificationsUpdated(QVariantList)));
    connect(this->tdLibReceiver, SIGNAL(notificationGroupUpdated(QVariantMap)), this, SIGNAL(notificationGroupUpdated(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(notificationUpdated(QVariantMap)), this, SIGNAL(notificationUpdated(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(chatNotificationSettingsUpdated(QString, QVariantMap)), this, SIGNAL(chatNotificationSettingsUpdated(QString, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(messageContentUpdated(qlonglong, qlonglong, QVariantMap)), this, SIGNAL(messageContentUpdated(qlonglong, qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(messagesDeleted(qlonglong, QList<qlonglong>)), this, SIGNAL(messagesDeleted(qlonglong, QList<qlonglong>)));
    connect(this->tdLibReceiver, SIGNAL(chats(QVariantMap)), this, SIGNAL(chatsReceived(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(chats(QVariantMap)), this, SLOT(handleChatsReceived(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(chat(QVariantMap)), this, SLOT(handleChatReceived(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(chatThemesUpdated(QVariantList)), this, SLOT(handleChatThemesUpdated(QVariantList)));
    connect(this->tdLibReceiver, SIGNAL(chatActiveStoriesUpdated(QVariantMap)), this, SIGNAL(chatActiveStoriesUpdated(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(activeStoryListReordered(QString, QVariantList)), this, SIGNAL(activeStoryListReordered(QString, QVariantList)));
    connect(this->tdLibReceiver, SIGNAL(storyListChatCountUpdated(QString, int)), this, SIGNAL(storyListChatCountUpdated(QString, int)));
    connect(this->tdLibReceiver, SIGNAL(storyReceived(QVariantMap)), this, SIGNAL(storyReceived(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(storyDeleted(qlonglong, int)), this, SIGNAL(storyDeleted(qlonglong, int)));
    connect(this->tdLibReceiver, SIGNAL(storiesListReceived(QVariantList, int, QString)), this, SIGNAL(storiesListReceived(QVariantList, int, QString)));
    connect(this->tdLibReceiver, SIGNAL(storyInteractionsReceived(int, QVariantList, int, int, int, QString)), this, SIGNAL(storyInteractionsReceived(int, QVariantList, int, int, int, QString)));
    connect(this->tdLibReceiver, SIGNAL(textTranslated(QString, QString)), this, SIGNAL(textTranslated(QString, QString)));
    connect(this->tdLibReceiver, SIGNAL(messageTextTranslated(qlonglong, qlonglong, QString)), this, SIGNAL(messageTextTranslated(qlonglong, qlonglong, QString)));
    connect(this->tdLibReceiver, SIGNAL(messageRichMessageTranslated(qlonglong, qlonglong, QVariantMap)), this, SIGNAL(messageRichMessageTranslated(qlonglong, qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(aiTextComposed(QString, QString, QVariantMap)), this, SIGNAL(aiTextComposed(QString, QString, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(chatMessageTranslated(qlonglong, qlonglong, QVariantMap)), this, SIGNAL(chatMessageTranslated(qlonglong, qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(aiTextFixed(QString, QVariantMap)), this, SIGNAL(aiTextFixed(QString, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(textCompositionStylesUpdated(QVariantList)), this, SLOT(handleTextCompositionStylesUpdated(QVariantList)));
    connect(this->tdLibReceiver, SIGNAL(textCompositionStyleReceived(QVariantMap, QString)), this, SIGNAL(textCompositionStyleReceived(QVariantMap, QString)));
    connect(this->tdLibReceiver, SIGNAL(messagePropertiesReceived(qlonglong, qlonglong, QVariantMap)), this, SIGNAL(messagePropertiesReceived(qlonglong, qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(proxiesReceived(QVariantList)), this, SLOT(handleProxiesReceived(QVariantList)));
    connect(this->tdLibReceiver, SIGNAL(proxyAdded(QVariantMap)), this, SIGNAL(proxyAdded(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(proxyPinged(QString, double)), this, SLOT(handleProxyPinged(QString, double)));
    connect(this->tdLibReceiver, SIGNAL(secretChat(qlonglong, QVariantMap)), this, SLOT(handleSecretChatReceived(qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(secretChatUpdated(qlonglong, QVariantMap)), this, SLOT(handleSecretChatUpdated(qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(recentStickersUpdated(QVariantList)), this, SIGNAL(recentStickersUpdated(QVariantList)));
    connect(this->tdLibReceiver, SIGNAL(stickers(QVariantList)), this, SIGNAL(stickersReceived(QVariantList)));
    connect(this->tdLibReceiver, SIGNAL(savedAnimations(QVariantList)), this, SIGNAL(savedAnimationsReceived(QVariantList)));
    connect(this->tdLibReceiver, SIGNAL(installedStickerSetsUpdated(QVariantList)), this, SIGNAL(installedStickerSetsUpdated(QVariantList)));
    connect(this->tdLibReceiver, SIGNAL(installedStickerSetsUpdatedByType(QVariantList, QString)), this, SIGNAL(installedStickerSetsUpdatedByType(QVariantList, QString)));
    connect(this->tdLibReceiver, SIGNAL(stickerSets(QVariantList, QString)), this, SLOT(handleStickerSets(QVariantList, QString)));
    connect(this->tdLibReceiver, SIGNAL(stickerSet(QVariantMap)), this, SIGNAL(stickerSetReceived(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(customEmojiStickers(QVariantList, QString)), this, SLOT(handleCustomEmojiStickers(QVariantList, QString)));
    connect(this->tdLibReceiver, SIGNAL(customEmojiStickers(QVariantList, QString)), this, SIGNAL(customEmojiStickersReceived(QVariantList, QString)));
    connect(this->tdLibReceiver, SIGNAL(chatMembers(QString, QVariantList, int)), this, SIGNAL(chatMembersReceived(QString, QVariantList, int)));
    connect(this->tdLibReceiver, SIGNAL(chatEventLogReceived(qlonglong, QVariantList)), this, SIGNAL(chatEventLogReceived(qlonglong, QVariantList)));
    connect(this->tdLibReceiver, SIGNAL(chatJoinRequests(qlonglong, int, QVariantList)), this, SIGNAL(chatJoinRequestsReceived(qlonglong, int, QVariantList)));
    connect(this->tdLibReceiver, SIGNAL(chatPendingJoinRequestsUpdated(qlonglong, QVariantMap)), this, SLOT(handleChatPendingJoinRequestsUpdated(qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(defaultBackgroundUpdated(bool, QVariantMap)), this, SLOT(handleDefaultBackgroundUpdated(bool, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(chatBackgroundUpdated(qlonglong, QVariantMap)), this, SLOT(handleChatBackgroundUpdated(qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(backgroundsReceived(QVariantList, QString)), this, SIGNAL(backgroundsReceived(QVariantList, QString)));
    connect(this->tdLibReceiver, SIGNAL(backgroundReceived(QVariantMap, QString)), this, SIGNAL(backgroundReceived(QVariantMap, QString)));
    connect(this->tdLibReceiver, SIGNAL(newChatJoinRequest(qlonglong, QVariantMap, QVariantMap)), this, SLOT(handleNewChatJoinRequest(qlonglong, QVariantMap, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(userFullInfo(QVariantMap)), this, SIGNAL(userFullInfoReceived(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(userFullInfoUpdated(QString, QVariantMap)), this, SIGNAL(userFullInfoUpdated(QString, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(basicGroupFullInfo(QString, QVariantMap)), this, SIGNAL(basicGroupFullInfoReceived(QString, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(basicGroupFullInfoUpdated(QString, QVariantMap)), this, SIGNAL(basicGroupFullInfoUpdated(QString, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(supergroupFullInfo(QString, QVariantMap)), this, SIGNAL(supergroupFullInfoReceived(QString, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(supergroupFullInfoUpdated(QString, QVariantMap)), this, SIGNAL(supergroupFullInfoUpdated(QString, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(userProfilePhotos(QString, QVariantList, int)), this, SIGNAL(userProfilePhotosReceived(QString, QVariantList, int)));
    connect(this->tdLibReceiver, SIGNAL(chatPermissionsUpdated(QString, QVariantMap)), this, SIGNAL(chatPermissionsUpdated(QString, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(chatPhotoUpdated(qlonglong, QVariantMap)), this, SIGNAL(chatPhotoUpdated(qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(chatTitleUpdated(QString, QString)), this, SIGNAL(chatTitleUpdated(QString, QString)));
    connect(this->tdLibReceiver, SIGNAL(chatPinnedUpdated(qlonglong, bool)), this, SIGNAL(chatPinnedUpdated(qlonglong, bool)));
    connect(this->tdLibReceiver, SIGNAL(chatPinnedMessageUpdated(qlonglong, qlonglong)), this, SIGNAL(chatPinnedMessageUpdated(qlonglong, qlonglong)));
    connect(this->tdLibReceiver, SIGNAL(messageIsPinnedUpdated(qlonglong, qlonglong, bool)), this, SLOT(handleMessageIsPinnedUpdated(qlonglong, qlonglong, bool)));
    connect(this->tdLibReceiver, SIGNAL(usersReceived(QString, QVariantList, int)), this, SIGNAL(usersReceived(QString, QVariantList, int)));
    connect(this->tdLibReceiver, SIGNAL(messageSendersReceived(QString, QVariantList, int)), this, SIGNAL(messageSendersReceived(QString, QVariantList, int)));
    connect(this->tdLibReceiver, SIGNAL(errorReceived(int, QString, QString)), this, SLOT(handleErrorReceived(int, QString, QString)));
    connect(this->tdLibReceiver, SIGNAL(contactsImported(QVariantList, QVariantList)), this, SIGNAL(contactsImported(QVariantList, QVariantList)));
    connect(this->tdLibReceiver, SIGNAL(messageEditedUpdated(qlonglong, qlonglong, QVariantMap)), this, SIGNAL(messageEditedUpdated(qlonglong, qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(chatIsMarkedAsUnreadUpdated(qlonglong, bool)), this, SIGNAL(chatIsMarkedAsUnreadUpdated(qlonglong, bool)));
    connect(this->tdLibReceiver, SIGNAL(chatIsTranslatableUpdated(qlonglong, bool)), this, SIGNAL(chatIsTranslatableUpdated(qlonglong, bool)));
    connect(this->tdLibReceiver, SIGNAL(chatDraftMessageUpdated(qlonglong, QVariantMap, QString)), this, SIGNAL(chatDraftMessageUpdated(qlonglong, QVariantMap, QString)));
    connect(this->tdLibReceiver, SIGNAL(chatReplyMarkupUpdated(qlonglong, QVariantMap)), this, SIGNAL(chatReplyMarkupUpdated(qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(inlineQueryResults(QString, QString, QVariantList, QString, QString, QString)), this, SIGNAL(inlineQueryResults(QString, QString, QVariantList, QString, QString, QString)));
    connect(this->tdLibReceiver, SIGNAL(callbackQueryAnswer(QString, bool, QString)), this, SIGNAL(callbackQueryAnswer(QString, bool, QString)));
    connect(this->tdLibReceiver, SIGNAL(userPrivacySettingRules(QVariantMap)), this, SLOT(handleUserPrivacySettingRules(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(userPrivacySettingRulesUpdated(QVariantMap)), this, SLOT(handleUpdatedUserPrivacySettingRules(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(messageInteractionInfoUpdated(qlonglong, qlonglong, QVariantMap)), this, SIGNAL(messageInteractionInfoUpdated(qlonglong, qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(okReceived(QString)), this, SLOT(handleOkReceived(QString)));
    connect(this->tdLibReceiver, SIGNAL(sessionsReceived(int, QVariantList)), this, SIGNAL(sessionsReceived(int, QVariantList)));
    connect(this->tdLibReceiver, SIGNAL(availableReactionsReceived(qlonglong, QStringList)), this, SIGNAL(availableReactionsReceived(qlonglong, QStringList)));
    connect(this->tdLibReceiver, SIGNAL(messageAddedReactionsReceived(qlonglong, QVariantList, int)), this, SIGNAL(messageAddedReactionsReceived(qlonglong, QVariantList, int)));
    connect(this->tdLibReceiver, SIGNAL(messageViewersReceived(qlonglong, QVariantList)), this, SIGNAL(messageViewersReceived(qlonglong, QVariantList)));
    connect(this->tdLibReceiver, SIGNAL(messageThreadInfoReceived(qlonglong, qlonglong, QVariantMap)), this, SIGNAL(messageThreadInfoReceived(qlonglong, qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(chatUnreadMentionCountUpdated(qlonglong, int)), this, SIGNAL(chatUnreadMentionCountUpdated(qlonglong, int)));
    connect(this->tdLibReceiver, SIGNAL(chatUnreadReactionCountUpdated(qlonglong, int)), this, SIGNAL(chatUnreadReactionCountUpdated(qlonglong, int)));
    connect(this->tdLibReceiver, SIGNAL(messageUnreadReactionsUpdated(qlonglong, qlonglong, QVariantList, int)), this, SIGNAL(messageUnreadReactionsUpdated(qlonglong, qlonglong, QVariantList, int)));
    connect(this->tdLibReceiver, SIGNAL(activeEmojiReactionsUpdated(QStringList)), this, SLOT(handleActiveEmojiReactionsUpdated(QStringList)));
    connect(this->tdLibReceiver, SIGNAL(forumTopicsReceived(qlonglong, QVariantList, int, qlonglong, qlonglong, qlonglong)), this, SLOT(handleForumTopicsReceived(qlonglong, QVariantList, int, qlonglong, qlonglong, qlonglong)));
    connect(this->tdLibReceiver, SIGNAL(forumTopicReceived(qlonglong, QVariantMap)), this, SIGNAL(forumTopicReceived(qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(forumTopicInfoUpdated(qlonglong, QVariantMap)), this, SIGNAL(forumTopicInfoUpdated(qlonglong, QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(forumTopicUpdated(qlonglong, qlonglong, qlonglong, qlonglong, int)), this, SIGNAL(forumTopicUpdated(qlonglong, qlonglong, qlonglong, qlonglong, int)));
    connect(this->tdLibReceiver, SIGNAL(chatFoldersReceived(QVariantList)), this, SIGNAL(chatFoldersReceived(QVariantList)));
    connect(this->tdLibReceiver, SIGNAL(chatFolderInfoReceived(QVariantMap)), this, SIGNAL(chatFolderInfoReceived(QVariantMap)));
    connect(this->tdLibReceiver, SIGNAL(chatFolderEditReceived(QVariantMap, qlonglong, int, bool)), this, SLOT(handleChatFolderEdit(QVariantMap, qlonglong, int, bool)));

    this->tdLibReceiver->start();
}

void TDLibWrapper::sendRequest(const QVariantMap &requestObject)
{
    if (this->isLoggingOut) {
        LOG("Sending request to TD Lib skipped as logging out is in progress, object type name:" << requestObject.value(_TYPE).toString());
        return;
    }
    LOG("Sending request to TD Lib, object type name:" << requestObject.value(_TYPE).toString());
    QJsonDocument requestDocument = QJsonDocument::fromVariant(requestObject);
    VERBOSE(requestDocument.toJson().constData());
    td_json_client_send(this->tdLibClient, requestDocument.toJson().constData());
}

QString TDLibWrapper::getVersion()
{
    return this->versionString;
}

TDLibWrapper::AuthorizationState TDLibWrapper::getAuthorizationState()
{
    return this->authorizationState;
}

QVariantMap TDLibWrapper::getAuthorizationStateData()
{
    return this->authorizationStateData;
}

TDLibWrapper::ConnectionState TDLibWrapper::getConnectionState()
{
    return this->connectionState;
}

void TDLibWrapper::setAuthenticationPhoneNumber(const QString &phoneNumber)
{
    LOG("Set authentication phone number " << phoneNumber);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setAuthenticationPhoneNumber");
    requestObject.insert("phone_number", phoneNumber);
    QVariantMap phoneNumberSettings;
    phoneNumberSettings.insert("allow_flash_call", false);
    phoneNumberSettings.insert("is_current_phone_number", true);
    requestObject.insert("settings", phoneNumberSettings);
    this->sendRequest(requestObject);
}

void TDLibWrapper::requestQrCodeAuthentication()
{
    // Login alternativo via QR: TDLib passa allo stato
    // authorizationStateWaitOtherDeviceConfirmation con un "link"
    // (tg://login?token=...) da mostrare come QR. Affianca il login via SMS,
    // non lo sostituisce: si può invocare allo stato WaitPhoneNumber.
    LOG("Requesting QR code authentication");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "requestQrCodeAuthentication");
    requestObject.insert("other_user_ids", QVariantList());
    this->sendRequest(requestObject);
}

void TDLibWrapper::acceptVoiceCall(qlonglong callId, bool isVideo)
{
    if (callId <= 0) {
        LOG("Skipping acceptCall because call ID is invalid:" << callId);
        return;
    }

    QVariantMap requestObject;
    requestObject.insert(_TYPE, "acceptCall");
    requestObject.insert(_EXTRA, QStringLiteral("acceptCall:%1").arg(callId));
    requestObject.insert("call_id", callId);
    requestObject.insert("is_video", isVideo);
    requestObject.insert("protocol", buildCallProtocol());
    this->sendRequest(requestObject);
}

void TDLibWrapper::discardVoiceCall(qlonglong callId, bool isDisconnected, int duration, bool isVideo, qlonglong connectionId)
{
    if (callId <= 0) {
        LOG("Skipping discardCall because call ID is invalid:" << callId);
        return;
    }

    QVariantMap discardReason;
    discardReason.insert(_TYPE, isDisconnected ? "callDiscardReasonDisconnected" : "callDiscardReasonHangup");

    QVariantMap requestObject;
    requestObject.insert(_TYPE, "discardCall");
    requestObject.insert(_EXTRA, QStringLiteral("discardCall:%1").arg(callId));
    requestObject.insert("call_id", callId);
    requestObject.insert("is_disconnected", isDisconnected);
    requestObject.insert("duration", duration < 0 ? 0 : duration);
    requestObject.insert("is_video", isVideo);
    requestObject.insert("connection_id", connectionId < 0 ? 0 : connectionId);
    requestObject.insert("reason", discardReason);
    this->sendRequest(requestObject);
}

void TDLibWrapper::sendCallSignalingData(qlonglong callId, const QByteArray &data)
{
    if (callId <= 0 || data.isEmpty()) {
        LOG("Skipping signaling data send due to invalid payload for call:" << callId);
        return;
    }

    QVariantMap requestObject;
    requestObject.insert(_TYPE, "sendCallSignalingData");
    requestObject.insert("call_id", callId);
    requestObject.insert("data", QString::fromUtf8(data.toBase64()));
    this->sendRequest(requestObject);
}

void TDLibWrapper::setAuthenticationCode(const QString &authenticationCode)
{
    LOG("Set authentication code " << authenticationCode);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "checkAuthenticationCode");
    requestObject.insert("code", authenticationCode);
    this->sendRequest(requestObject);
}

void TDLibWrapper::setAuthenticationPassword(const QString &authenticationPassword)
{
    LOG("Set authentication password " << authenticationPassword);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "checkAuthenticationPassword");
    requestObject.insert("password", authenticationPassword);
    this->sendRequest(requestObject);
}

void TDLibWrapper::registerUser(const QString &firstName, const QString &lastName)
{
    LOG("Register User " << firstName << lastName);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "registerUser");
    requestObject.insert(FIRST_NAME, firstName);
    requestObject.insert(LAST_NAME, lastName);
    this->sendRequest(requestObject);
}

void TDLibWrapper::logout()
{
    LOG("Logging out");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "logOut");
    this->sendRequest(requestObject);
    this->isLoggingOut = true;

}

void TDLibWrapper::getChats()
{
    LOG("Getting chats");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "loadChats");
    requestObject.insert("limit", INT_MAX);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getChatFolders()
{
    LOG("Getting chat folders");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getChatFolders");
    this->sendRequest(requestObject);
}

void TDLibWrapper::addChatToFolder(qlonglong chatId, int folderId)
{
    // TDLib non ha un'API diretta "aggiungi chat a cartella": si recupera la
    // cartella (getChatFolder), si aggiunge il chatId a included_chat_ids e si
    // rimanda indietro con editChatFolder. L'@extra trasporta chatId+folderId fino
    // alla risposta (vedi handleChatFolderForAdd).
    LOG("Adding chat to folder" << chatId << folderId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getChatFolder");
    requestObject.insert("chat_folder_id", folderId);
    requestObject.insert(_EXTRA, QString("addChatToFolder:%1:%2").arg(chatId).arg(folderId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::removeChatFromFolder(qlonglong chatId, int folderId)
{
    // Come addChatToFolder ma in rimozione: getChatFolder -> togli chatId da
    // included_chat_ids -> editChatFolder (vedi handleChatFolderEdit).
    LOG("Removing chat from folder" << chatId << folderId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getChatFolder");
    requestObject.insert("chat_folder_id", folderId);
    requestObject.insert(_EXTRA, QString("removeChatFromFolder:%1:%2").arg(chatId).arg(folderId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::handleChatFolderEdit(const QVariantMap &folder, qlonglong chatId, int folderId, bool add)
{
    QVariantMap chatFolder = folder;
    chatFolder.remove(_EXTRA); // l'@extra è della richiesta, non va dentro l'oggetto

    QVariantList included = chatFolder.value("included_chat_ids").toList();
    if (add) {
        for (const QVariant &v : included) {
            if (v.toLongLong() == chatId) {
                LOG("Chat already in folder" << chatId << folderId);
                return; // già presente: niente da fare
            }
        }
        included.append(chatId);
        chatFolder.insert("included_chat_ids", included);
        // Se era esclusa esplicitamente, togliamola dagli esclusi.
        QVariantList excluded = chatFolder.value("excluded_chat_ids").toList();
        QVariantList newExcluded;
        for (const QVariant &v : excluded) {
            if (v.toLongLong() != chatId) {
                newExcluded.append(v);
            }
        }
        chatFolder.insert("excluded_chat_ids", newExcluded);
    } else {
        QVariantList newIncluded;
        bool found = false;
        for (const QVariant &v : included) {
            if (v.toLongLong() == chatId) {
                found = true;
            } else {
                newIncluded.append(v);
            }
        }
        if (!found) {
            LOG("Chat not in folder included list" << chatId << folderId);
            return;
        }
        chatFolder.insert("included_chat_ids", newIncluded);
    }

    QVariantMap requestObject;
    requestObject.insert(_TYPE, "editChatFolder");
    requestObject.insert("chat_folder_id", folderId);
    requestObject.insert("folder", chatFolder);
    this->sendRequest(requestObject);
}

void TDLibWrapper::downloadFile(int fileId)
{
    LOG("Downloading file " << fileId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "downloadFile");
    requestObject.insert("file_id", fileId);
    requestObject.insert("synchronous", false);
    requestObject.insert("offset", 0);
    requestObject.insert("limit", 0);
    requestObject.insert("priority", 1);
    this->sendRequest(requestObject);
}

void TDLibWrapper::openChat(const QString &chatId)
{
    LOG("Opening chat " << chatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "openChat");
    requestObject.insert(CHAT_ID, chatId);
    this->sendRequest(requestObject);
    // Aprire una chat (da home o da notifica) deve SEMPRE azzerare il badge dei
    // non letti in home, subito: lo segnaliamo al ChatListModel.
    emit chatOpened(chatId.toLongLong());
}

void TDLibWrapper::closeChat(const QString &chatId)
{
    LOG("Closing chat " << chatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "closeChat");
    requestObject.insert(CHAT_ID, chatId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::optimizeStorage()
{
    // Throttle: scorrere/uscire da molte chat in fretta non deve scatenare un
    // optimizeStorage ogni volta (è un lavoro non banale lato TDLib). Max 1/2min.
    static qint64 lastRunMs = 0;
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    if (lastRunMs != 0 && (nowMs - lastRunMs) < 120000) {
        return;
    }
    lastRunMs = nowMs;

    LOG("Optimizing storage (pruning cached media, releasing FileNodes)");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "optimizeStorage");
    // Tetto morbido alla cache file su disco: oltre ~300MB TDLib elimina i media
    // più vecchi e rilascia i relativi FileNode tenuti in RAM (il "trattenuto" del
    // deep-scroll). Re-scaricabili on-demand: tradiamo disco/banda per stabilità RAM.
    requestObject.insert("size", static_cast<qint64>(300) * 1024 * 1024);
    // ttl = secondi dall'ultimo accesso oltre i quali un file va comunque buttato.
    // ⛔ MAI 0: per TDLib (FileGcWorker.cpp) 0 = «tutto ciò che non è dei 60s di
    // immunità» ⇒ a ogni uscita da una chat spariva OGNI foto/video già visto, e il
    // visore a schermo intero restava nero sul file cancellato (30/11, 4.1.1).
    // 15 giorni: lo spazio lo tiene a bada il tetto di `size` (più vecchi per primi).
    requestObject.insert("ttl", 15 * 24 * 60 * 60);
    // ⛔ count = NUMERO MASSIMO di file tenuti, non «nessun limite»: 0 ⇒ TDLib li
    // cancellava TUTTI (FileGcWorker: remove_count = files.size() - 0). -1 = default
    // TDLib (40000): il tetto vero resta `size`. Scoperto il 01/12 dal collaudo:
    // col solo ttl corretto le foto sparivano lo stesso.
    requestObject.insert("count", -1);
    // I file usati negli ultimi 60s sono immuni: non buttiamo ciò che si è appena visto.
    requestObject.insert("immunity_delay", 60);
    // Solo i tipi pesanti che si accumulano scrollando i canali (no sticker/emoji,
    // che sono piccoli e fastidiosi da ri-scaricare).
    QVariantList fileTypes;
    const QStringList types { "fileTypePhoto", "fileTypeVideo", "fileTypeAnimation",
                              "fileTypeDocument", "fileTypeVideoNote" };
    for (const QString &t : types) {
        QVariantMap fileType;
        fileType.insert(_TYPE, t);
        fileTypes.append(fileType);
    }
    requestObject.insert("file_types", fileTypes);
    requestObject.insert("return_deleted_file_statistics", false);
    this->sendRequest(requestObject);
}

// RSS corrente in kB da /proc/self/statm (campo 2 = pagine residenti).
// Allocator-agnostico: vale sia con glibc che con eventuali preload.
static qint64 currentRssKb()
{
    QFile statm(QStringLiteral("/proc/self/statm"));
    if (!statm.open(QIODevice::ReadOnly)) {
        return 0;
    }
    const QList<QByteArray> fields = statm.readAll().split(' ');
    if (fields.size() < 2) {
        return 0;
    }
    return fields.at(1).toLongLong() * (sysconf(_SC_PAGESIZE) / 1024);
}

void TDLibWrapper::setUiVisible(bool visible)
{
    if (visible) {
        this->uiHiddenSinceMs = 0;
    } else if (this->uiHiddenSinceMs == 0) {
        this->uiHiddenSinceMs = QDateTime::currentMSecsSinceEpoch();
    }
}

void TDLibWrapper::handleDisplayStatusForRecycle(const QString &status)
{
    const int newState = (status == QLatin1String("off")) ? 0 : 1;
    if (newState == this->displayState) {
        return;
    }
    this->displayState = newState;
    this->displayChangedMs = QDateTime::currentMSecsSinceEpoch();
    if (newState == 0) {
        // Schermo appena spento: e' il momento buono per riciclare, senza
        // aspettare il prossimo tick dei 5 minuti (che a telefono sospeso
        // arriva in ritardo, tipicamente proprio alla riaccensione).
        QTimer::singleShot(20000, this, &TDLibWrapper::checkMemoryRecycle);
    }
}

// Vero se ora si puo' fare l'execv senza far sparire una finestra sotto al
// compositor. 29/09/2026: un execv 6 s dopo l'accensione dello schermo, con la
// finestra ancora come cover nello switcher, ha fatto cadere lipstick (SIGSEGV
// in WindowPixmapItem::handleWindowSizeChanged su una surface gia' morta).
bool TDLibWrapper::recycleExecvIsSafe(bool checkWindows, QString *reason) const
{
    if (this->uiHiddenSinceMs == 0) {
        *reason = QStringLiteral("UI riattivata");
        return false;
    }
    if (this->displayState == 1) {
        *reason = QStringLiteral("schermo acceso");
        return false;
    }
    if (this->displayState == 0
            && QDateTime::currentMSecsSinceEpoch() - this->displayChangedMs < 15000) {
        *reason = QStringLiteral("schermo spento da meno di 15 s");
        return false;
    }
    for (QWindow *window : QGuiApplication::allWindows()) {
        if (checkWindows && window->isVisible()) {
            *reason = QStringLiteral("finestra di nuovo visibile");
            return false;
        }
    }
    return true;
}

void TDLibWrapper::handleCallStateForRecycle(const QVariantMap &call)
{
    const QString stateType = call.value("state").toMap().value(_TYPE).toString();
    this->callOngoing = (stateType != QLatin1String("callStateDiscarded")
                         && stateType != QLatin1String("callStateError"));
}

// ANTI-RAM Strada C: riciclo del client TDLib. Chiamato dal timer periodico;
// se le condizioni di riposo sono soddisfatte manda "close" a TDLib. Il resto
// avviene in handleAuthorizationStateChanged: su authorizationStateClosed il
// client viene distrutto e ricreato (con isRecycling attivo NON si cancella il
// database, quindi l'autenticazione riparte da sola fino a Ready) e gli stati
// intermedi non vengono emessi verso la QML (riciclo silenzioso).
void TDLibWrapper::setMemoryRecycleEnabled(bool enabled)
{
    this->memoryRecycleEnabled = enabled;
}

void TDLibWrapper::closeAndExit()
{
    if (this->exitAfterClose) {
        return;
    }
    this->exitAfterClose = true;
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "close");
    this->sendRequest(requestObject);
    // Se TDLib non conferma (rete appesa, client gia' chiuso) si esce lo stesso.
    QTimer::singleShot(8000, this, []() {
        qWarning() << "[UNIFIEDPUSH] TDLib non ha confermato la chiusura in 8 s: esco comunque";
        ::_exit(0);
    });
}

void TDLibWrapper::checkMemoryRecycle()
{
    if (!this->memoryRecycleEnabled || this->isRecycling || this->authorizationState != AuthorizationState::AuthorizationReady) {
        return;
    }
    if (this->uiHiddenSinceMs == 0
            || QDateTime::currentMSecsSinceEpoch() - this->uiHiddenSinceMs < this->recycleHiddenGraceMs) {
        return;
    }
    if (this->callOngoing) {
        return;
    }
    // Solo a schermo spento (e non appena spento): con lo schermo acceso
    // lipstick ridisegna switcher e cover, ed e' li' che l'execv lo fa cadere.
    if (this->displayState == 1
            || (this->displayState == 0
                && QDateTime::currentMSecsSinceEpoch() - this->displayChangedMs < 15000)) {
        return;
    }
    const qint64 rssKb = currentRssKb();
    if (rssKb < this->recycleRssThresholdKb) {
        return;
    }
    // qWarning e non LOG: i ricicli sono rari e devono finire nel journal anche
    // in release (qCDebug delle categorie custom è filtrato di default su SFOS).
    qWarning() << "[RECYCLE] RSS" << rssKb << "kB >= soglia" << this->recycleRssThresholdKb
               << "kB e UI nascosta: avvio il riciclo (close + restart processo)";
    this->isRecycling = true;
    this->rssBeforeRecycleKb = rssKb;
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "close");
    this->sendRequest(requestObject);
}

void TDLibWrapper::restartProcess()
{
    // Riavvio dell'intero processo via execv: il kernel libera TUTTA la memoria
    // (cosa che il riciclo del solo client non faceva — glibc tratteneva le
    // pagine). Il "close" a TDLib (in checkMemoryRecycle) ha già flushato il DB,
    // quindi il nuovo processo lo rilegge e si riautentica da solo. Stesso PID.
    qWarning() << "[RECYCLE] riavvio del processo (execv) per liberare la RAM";

    // Ricostruisci argv dal cmdline originale.
    QFile cmdlineFile(QStringLiteral("/proc/self/cmdline"));
    if (!cmdlineFile.open(QIODevice::ReadOnly)) {
        qWarning() << "[RECYCLE] impossibile leggere /proc/self/cmdline, niente restart";
        return;
    }
    const QByteArray raw = cmdlineFile.readAll();
    cmdlineFile.close();
    QVector<QByteArray> args;
    for (const QByteArray &part : raw.split('\0')) {
        if (!part.isEmpty()) {
            args.append(part);
        }
    }
    if (args.isEmpty()) {
        qWarning() << "[RECYCLE] cmdline vuota, niente restart";
        return;
    }
    // Il riciclo avviene con la UI NASCOSTA: il processo nuovo deve rinascere
    // headless. Ma "--daemon" c'è solo se ad avviarci è stata l'unità di
    // autostart; aprendo dall'icona la cmdline ne è priva, e senza questo
    // l'execv rilancerebbe l'app in modalità interfaccia, prendendosi lo
    // schermo sopra quello che l'utente sta facendo. Va fatto QUI, prima di
    // costruire argv: l'append può riallocare il vettore.
    if (!args.contains(QByteArrayLiteral("--daemon"))) {
        args.append(QByteArrayLiteral("--daemon"));
    }
    QVector<char*> argv;
    argv.reserve(args.size() + 1);
    for (QByteArray &arg : args) {
        argv.append(arg.data());
    }
    argv.append(nullptr);

    // Marca tutti gli FD ereditabili come close-on-exec (D-Bus, Wayland,
    // socket/thread TDLib, file del DB): senza questo il nuovo processo non
    // riacquisirebbe il nome di servizio D-Bus (resterebbe su un socket
    // ereditato). stdin/out/err restano.
    //
    // ⚠️ NON usare ::close() qui, come si faceva fino alla 2.9: i thread di
    // TDLib sono ancora vivi (il client viene distrutto DOPO, nel chiamante),
    // e chiudergli sotto l'eventfd dello scheduler faceva fallire la read di
    // ServiceActor2 con EBADF -> TDLib andava in LOG(FATAL) -> abort().
    // Era una gara con l'execv, che l'execv perdeva quando c'era molta RAM da
    // smontare (visto sul campo il 2026-08-12: crash a 694 MB di RSS).
    // Con FD_CLOEXEC la gara sparisce per costruzione: in execve il kernel fa
    // de_thread() -- cioe' uccide tutti gli altri thread -- PRIMA di
    // do_close_on_exec(), quindi nessun thread puo' piu' vedere un fd chiuso.
    // In piu' rende finalmente utilizzabile il fallback qui sotto: se execv
    // fallisce, gli fd sono ancora validi e il riciclo in-place puo' davvero
    // funzionare (con il close() ereditavamo un processo senza D-Bus ne' DB).
    long maxFd = sysconf(_SC_OPEN_MAX);
    if (maxFd < 3) {
        maxFd = 1024;
    }
    for (int fd = 3; fd < maxFd; ++fd) {
        ::fcntl(fd, F_SETFD, FD_CLOEXEC);
    }

    ::execv("/proc/self/exe", argv.data());
    // Solo se execv fallisce arriviamo qui: il chiamante farà il fallback.
    qWarning() << "[RECYCLE] execv fallito (errno" << errno << "), fallback al riciclo del client";
}

// Distrugge il client TDLib chiuso e ne crea uno nuovo. Al riciclo il DB
// resta (l'auth riparte da sola fino a Ready), al logout vero si butta.
void TDLibWrapper::recreateClientAfterClose()
{
    qDeleteAll(this->basicGroups);
    qDeleteAll(this->superGroups);
    this->basicGroups.clear();
    this->superGroups.clear();
    this->usersById.clear();
    this->usersByName.clear();
    this->tdLibReceiver->setActive(false);
    while (this->tdLibReceiver->isRunning()) {
        QCoreApplication::processEvents(QEventLoop::AllEvents, 1000);
    }
    td_json_client_destroy(this->tdLibClient);
    this->tdLibReceiver->terminate();
    // Senza deleteLater ogni riciclo lascerebbe in giro un QThread morto.
    this->tdLibReceiver->deleteLater();
    if (!this->isRecycling) {
        // Solo al logout vero: la sessione è revocata, il database va buttato.
        // Al riciclo anti-RAM il database DEVE restare: è quello che permette
        // al nuovo client di riautenticarsi da solo fino a Ready.
        QDir tdLibPath(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + "/tdlib");
        tdLibPath.removeRecursively();
    }
    this->tdLibClient = td_json_client_create();
    initializeTDLibReceiver();
    if (this->isRecycling) {
        // Le opzioni TDLib sono per-client: senza riapplicarle il nuovo client
        // perderebbe message_unload_delay e tornerebbe ad accumulare messaggi.
        this->applyAntiRamOptions();
    }
}

void TDLibWrapper::joinChat(const QString &chatId)
{
    LOG("Joining chat " << chatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "joinChat");
    requestObject.insert(CHAT_ID, chatId);
    this->joinChatRequested = true;
    this->sendRequest(requestObject);
}

void TDLibWrapper::leaveChat(const QString &chatId)
{
    LOG("Leaving chat " << chatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "leaveChat");
    requestObject.insert(CHAT_ID, chatId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::deleteChat(qlonglong chatId)
{
    LOG("Deleting chat " << chatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "deleteChat");
    requestObject.insert(CHAT_ID, chatId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getChatHistory(qlonglong chatId, qlonglong fromMessageId, int offset, int limit, bool onlyLocal)
{
    LOG("Retrieving chat history" << chatId << fromMessageId << offset << limit << onlyLocal);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getChatHistory");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("from_message_id", fromMessageId);
    requestObject.insert("offset", offset);
    requestObject.insert("limit", limit);
    requestObject.insert("only_local", onlyLocal);
    this->sendRequest(requestObject);
}

void TDLibWrapper::viewMessage(qlonglong chatId, qlonglong messageId, bool force)
{
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "viewMessages");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("force_read", force);
    // SONDA 2.9.5 #16: l'@extra torna indietro dentro l'eventuale errore, cosi'
    // [TDERR] dice QUALE viewMessages e' stato rifiutato e per quale thread.
    requestObject.insert(_EXTRA, QStringLiteral("viewMessages:%1:%2").arg(chatId).arg(currentMessageThreadId));
    QVariantMap sourceObject;
    // Se siamo in un topic forum (incluso "General" = 1), passa sempre
    // message_thread_id per aggiornare correttamente i contatori unread del topic.
    if (currentMessageThreadId > 0) {
        requestObject.insert("message_thread_id", currentMessageThreadId);
        // Forum topic vs discussion thread di canale: TDLib rifiuta
        // messageSourceForumTopicHistory su chat non-forum ("Chat is not a forum").
        sourceObject.insert(_TYPE, currentChatIsForum ? "messageSourceForumTopicHistory"
                                                      : "messageSourceMessageThreadHistory");
    } else {
        sourceObject.insert(_TYPE, "messageSourceChatHistory");
    }
    requestObject.insert("source", sourceObject);
    QVariantList messageIds;
    messageIds.append(messageId);
    requestObject.insert("message_ids", messageIds);
    // qWarning e non LOG: vedi la nota in TDLibReceiver::processError — le
    // categorie `rootelegram.*` non arrivano al journal del device.
    qWarning() << "[VIEWMSG] chat" << chatId << "msg" << messageId
               << "| thread" << currentMessageThreadId
               << "| forum" << currentChatIsForum
               << "| source" << sourceObject.value(_TYPE).toString()
               << "| force" << force;
    this->sendRequest(requestObject);
}

void TDLibWrapper::viewMessageFromNotification(qlonglong chatId, qlonglong messageId)
{
    // Come viewMessage(force=true), ma senza il thread/forum della chat aperta
    // in quel momento (puo' essere un'altra chat): la sorgente e' la notifica,
    // e segnare letto l'ultimo messaggio segna letto tutto cio' che lo precede.
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "viewMessages");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("force_read", true);
    requestObject.insert(_EXTRA, QStringLiteral("viewMessagesNotification:%1").arg(chatId));
    QVariantMap sourceObject;
    sourceObject.insert(_TYPE, "messageSourceNotification");
    requestObject.insert("source", sourceObject);
    QVariantList messageIds;
    messageIds.append(messageId);
    requestObject.insert("message_ids", messageIds);
    qWarning() << "[VIEWMSG] da notifica: chat" << chatId << "msg" << messageId;
    this->sendRequest(requestObject);
}

void TDLibWrapper::removeNotificationGroup(int notificationGroupId, int maxNotificationId)
{
    // Contratto TDLib: va chiamato quando è l'UTENTE a rimuovere la notifica
    // (tap o clear dalla vista eventi). Senza questa chiamata TDLib tiene il
    // gruppo attivo nel suo DB e lo ri-manda in updateActiveNotifications al
    // prossimo avvio del client (= a ogni riciclo anti-RAM) → notifiche fantasma.
    LOG("Removing notification group" << notificationGroupId << "up to" << maxNotificationId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "removeNotificationGroup");
    requestObject.insert("notification_group_id", notificationGroupId);
    requestObject.insert("max_notification_id", maxNotificationId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::sendChatAction(qlonglong chatId, const QString &action)
{
    // "sta scrivendo…" lato nostro (#17): informa l'altro che stiamo digitando
    // (chatActionTyping) o un'altra azione; chatActionCancel per fermare.
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "sendChatAction");
    requestObject.insert(CHAT_ID, chatId);
    if (currentMessageThreadId > 0) {
        requestObject.insert("message_thread_id", currentMessageThreadId);
    }
    QVariantMap actionObject;
    actionObject.insert(_TYPE, action.isEmpty() ? QStringLiteral("chatActionTyping") : action);
    requestObject.insert("action", actionObject);
    this->sendRequest(requestObject);
}

void TDLibWrapper::pinMessage(const QString &chatId, const QString &messageId, bool disableNotification, bool onlyForSelf)
{
    LOG("Pin message to chat" << chatId << messageId << disableNotification << "onlyForSelf:" << onlyForSelf);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "pinChatMessage");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    requestObject.insert("disable_notification", disableNotification);
    requestObject.insert("only_for_self", onlyForSelf);
    this->sendRequest(requestObject);
}

void TDLibWrapper::unpinMessage(const QString &chatId, const QString &messageId)
{
    LOG("Unpin message from chat" << chatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "unpinChatMessage");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    requestObject.insert(_EXTRA, "unpinChatMessage:" + chatId);
    this->sendRequest(requestObject);
}

static bool compareReplacements(const QVariant &replacement1, const QVariant &replacement2)
{
    const QVariantMap replacementMap1 = replacement1.toMap();
    const QVariantMap replacementMap2 = replacement2.toMap();

    if (replacementMap1.value("startIndex").toInt() < replacementMap2.value("startIndex").toInt()) {
        return true;
    } else {
        return false;
    }
}
static bool compareEntitiesByOffset(const QVariant &entity1, const QVariant &entity2)
{
    return entity1.toMap().value("offset").toInt() < entity2.toMap().value("offset").toInt();
}
static void adjustEntityOffsetsForRangeReplacement(QVariantList &entities, int replaceStart, int replacedLength, int insertedLength)
{
    const int replaceEnd = replaceStart + replacedLength;
    const int offsetDelta = insertedLength - replacedLength;
    for (int i = 0; i < entities.size(); i++) {
        QVariantMap entity = entities.at(i).toMap();
        int offset = entity.value("offset").toInt();
        int length = entity.value("length").toInt();
        const int end = offset + length;
        if (end <= replaceStart) {
            continue;
        }
        if (offset >= replaceEnd) {
            entity.insert("offset", offset + offsetDelta);
            entities[i] = entity;
            continue;
        }
        // Overlap with replaced text, entity can't be mapped reliably anymore.
        entity.insert("length", 0);
        entities[i] = entity;
    }
}
static int removedMarkerCharactersBeforePosition(int position, int openingMarkerStart, int markerLength, int closingMarkerStart)
{
    int removed = 0;
    if (position > openingMarkerStart) {
        removed += std::min(markerLength, position - openingMarkerStart);
    }
    if (position > closingMarkerStart) {
        removed += std::min(markerLength, position - closingMarkerStart);
    }
    return removed;
}
static int overlapLength(int rangeStart, int rangeEnd, int markerStart, int markerEnd)
{
    return std::max(0, std::min(rangeEnd, markerEnd) - std::max(rangeStart, markerStart));
}
static void adjustEntityOffsetsForRemovedWrapMarkers(QVariantList &entities, int markerStart, int markerLength, int innerLength)
{
    const int openingMarkerStart = markerStart;
    const int openingMarkerEnd = openingMarkerStart + markerLength;
    const int closingMarkerStart = openingMarkerEnd + innerLength;
    const int closingMarkerEnd = closingMarkerStart + markerLength;
    for (int i = 0; i < entities.size(); i++) {
        QVariantMap entity = entities.at(i).toMap();
        const int originalOffset = entity.value("offset").toInt();
        const int originalLength = entity.value("length").toInt();
        const int entityEnd = originalOffset + originalLength;

        int offset = originalOffset - removedMarkerCharactersBeforePosition(originalOffset, openingMarkerStart, markerLength, closingMarkerStart);
        int length = originalLength;

        length -= overlapLength(originalOffset, entityEnd, openingMarkerStart, openingMarkerEnd);
        length -= overlapLength(originalOffset, entityEnd, closingMarkerStart, closingMarkerEnd);
        if (length < 0) {
            length = 0;
        }
        entity.insert("offset", offset);
        entity.insert("length", length);
        entities[i] = entity;
    }
}
static void extractDelimitedEntity(QString &messageText, const QString &delimiter, const QString &entityTypeName, QVariantList &entities)
{
    const int delimiterLength = delimiter.length();
    int searchFrom = 0;
    while (searchFrom < messageText.length()) {
        const int markerStart = messageText.indexOf(delimiter, searchFrom);
        if (markerStart < 0) {
            break;
        }
        const int innerStart = markerStart + delimiterLength;
        const int markerEnd = messageText.indexOf(delimiter, innerStart);
        if (markerEnd < 0) {
            break;
        }
        if (markerEnd == innerStart) {
            searchFrom = markerEnd + delimiterLength;
            continue;
        }
        const int innerLength = markerEnd - innerStart;

        adjustEntityOffsetsForRemovedWrapMarkers(entities, markerStart, delimiterLength, innerLength);

        QVariantMap entityType;
        entityType.insert(_TYPE, entityTypeName);
        QVariantMap entity;
        entity.insert("offset", markerStart);
        entity.insert("length", innerLength);
        entity.insert(TYPE, entityType);
        entities.append(entity);

        // Remove closing marker first to preserve opening marker index
        messageText.remove(markerEnd, delimiterLength);
        messageText.remove(markerStart, delimiterLength);
        searchFrom = markerStart + innerLength;
    }
}
static QVariantMap formattedTextFromMessage(const QString &message, const QVariantList &additionalEntities = QVariantList())
{
    QString processedMessage = message;
    QVariantList entities;
    if (!additionalEntities.isEmpty()) {
        QListIterator<QVariant> additionalEntitiesIterator(additionalEntities);
        while (additionalEntitiesIterator.hasNext()) {
            const QVariantMap nextEntity = additionalEntitiesIterator.next().toMap();
            const int offset = nextEntity.value("offset").toInt();
            const int length = nextEntity.value("length").toInt();
            if (offset < 0 || length <= 0 || (offset + length) > processedMessage.length()) {
                continue;
            }
            // #4 stadio 2: la lista non contiene piu' solo emoji personalizzate. Chi ha
            // gia' il suo `type` (gli stili che ComposerFormatter legge dal documento del
            // composer) passa di qui intatto; chi ha solo un custom_emoji_id e' la vecchia
            // forma, e gli costruiamo il tipo come si e' sempre fatto.
            const QVariantMap providedType = nextEntity.value(TYPE).toMap();
            if (!providedType.value(_TYPE).toString().isEmpty()) {
                QVariantMap entity;
                entity.insert("offset", offset);
                entity.insert("length", length);
                entity.insert(TYPE, providedType);
                entities.append(entity);
                continue;
            }
            const QString customEmojiId = nextEntity.value("custom_emoji_id").toString();
            if (customEmojiId.isEmpty()) {
                continue;
            }
            QVariantMap entity;
            entity.insert("offset", offset);
            entity.insert("length", length);
            QVariantMap entityType;
            entityType.insert(_TYPE, "textEntityTypeCustomEmoji");
            entityType.insert("custom_emoji_id", customEmojiId);
            entity.insert(TYPE, entityType);
            entities.append(entity);
        }
    }

    // Postprocess @-mentioning with internal user IDs: @12345(John Doe)
    QVariantList replacements;
    QRegularExpression atMentionIdRegex("\\@(\\d+)\\(([^\\)]+)\\)");
    QRegularExpressionMatchIterator atMentionIdMatchIterator = atMentionIdRegex.globalMatch(processedMessage);
    while (atMentionIdMatchIterator.hasNext()) {
        QRegularExpressionMatch nextAtMentionId = atMentionIdMatchIterator.next();
        QVariantMap replacement;
        replacement.insert("startIndex", nextAtMentionId.capturedStart(0));
        replacement.insert("length", nextAtMentionId.capturedLength(0));
        replacement.insert("userId", nextAtMentionId.captured(1));
        replacement.insert("plainText", nextAtMentionId.captured(2));
        replacements.append(replacement);
    }
    if (!replacements.isEmpty()) {
        std::sort(replacements.begin(), replacements.end(), compareReplacements);
        QListIterator<QVariant> replacementsIterator(replacements);
        int offsetCorrection = 0;
        while (replacementsIterator.hasNext()) {
            QVariantMap nextReplacement = replacementsIterator.next().toMap();
            int replacementStartOffset = nextReplacement.value("startIndex").toInt();
            int replacementLength = nextReplacement.value("length").toInt();
            QString replacementPlainText = nextReplacement.value("plainText").toString();
            int actualReplacementOffset = replacementStartOffset - offsetCorrection;
            adjustEntityOffsetsForRangeReplacement(entities, actualReplacementOffset, replacementLength, replacementPlainText.length());
            processedMessage = processedMessage.replace(actualReplacementOffset, replacementLength, replacementPlainText);
            QVariantMap entity;
            entity.insert("offset", actualReplacementOffset);
            entity.insert("length", replacementPlainText.length());
            QVariantMap entityType;
            entityType.insert(_TYPE, "textEntityTypeMentionName");
            entityType.insert("user_id", nextReplacement.value("userId").toString());
            entity.insert(TYPE, entityType);
            entities.append(entity);
            offsetCorrection += replacementLength - replacementPlainText.length();
        }
    }

    // Lightweight markup support: **bold**, __italic__, ++underline++, ~~strikethrough~~, `mono`, ||spoiler||
    extractDelimitedEntity(processedMessage, "`", "textEntityTypeCode", entities);
    extractDelimitedEntity(processedMessage, "**", "textEntityTypeBold", entities);
    extractDelimitedEntity(processedMessage, "__", "textEntityTypeItalic", entities);
    extractDelimitedEntity(processedMessage, "++", "textEntityTypeUnderline", entities);
    extractDelimitedEntity(processedMessage, "~~", "textEntityTypeStrikethrough", entities);
    extractDelimitedEntity(processedMessage, "||", "textEntityTypeSpoiler", entities);

    if (!entities.isEmpty()) {
        QVariantList filteredEntities;
        QListIterator<QVariant> entitiesIterator(entities);
        while (entitiesIterator.hasNext()) {
            const QVariantMap entity = entitiesIterator.next().toMap();
            const int offset = entity.value("offset").toInt();
            const int length = entity.value("length").toInt();
            if (offset < 0 || length <= 0 || (offset + length) > processedMessage.length()) {
                continue;
            }
            filteredEntities.append(entity);
        }
        entities = filteredEntities;
        if (!entities.isEmpty()) {
            std::sort(entities.begin(), entities.end(), compareEntitiesByOffset);
        }
    }

    QVariantMap formattedText;
    formattedText.insert("text", processedMessage);
    formattedText.insert(_TYPE, "formattedText");
    if (!entities.isEmpty()) {
        formattedText.insert("entities", entities);
    }
    return formattedText;
}
static QVariantMap customEmojiThumbnailFileMap(const QVariantMap &sticker)
{
    return sticker.value("thumbnail").toMap().value("file").toMap();
}
static QVariantMap customEmojiStickerFileMap(const QVariantMap &sticker)
{
    return sticker.value("sticker").toMap();
}
static QString customEmojiIdFromSticker(const QVariantMap &sticker)
{
    QString customEmojiId = sticker.value("custom_emoji_id").toString();
    if (!customEmojiId.isEmpty()) {
        return customEmojiId;
    }
    const QVariantMap fullType = sticker.value("full_type").toMap();
    if (!fullType.isEmpty() && fullType.value(_TYPE).toString() == QLatin1String("stickerFullTypeCustomEmoji")) {
        customEmojiId = fullType.value("custom_emoji_id").toString();
        if (!customEmojiId.isEmpty()) {
            return customEmojiId;
        }
    }
    const QVariantMap stickerType = sticker.value(TYPE).toMap();
    if (!stickerType.isEmpty() && stickerType.value(_TYPE).toString() == QLatin1String("stickerTypeCustomEmoji")) {
        customEmojiId = stickerType.value("custom_emoji_id").toString();
    }
    return customEmojiId;
}
static bool customEmojiStickerSupportsInlineImage(const QVariantMap &sticker)
{
    const QString formatType = sticker.value("format").toMap().value(_TYPE).toString();
    if (formatType.isEmpty()) {
        return true;
    }
    return formatType == QLatin1String("stickerFormatWebp");
}
static QString customEmojiAssetPathFromSticker(const QVariantMap &sticker)
{
    const bool supportsInlineSticker = customEmojiStickerSupportsInlineImage(sticker);
    const QVariantMap stickerFile = customEmojiStickerFileMap(sticker);
    const QString stickerPath = stickerFile.value("local").toMap().value("path").toString();
    if (supportsInlineSticker && !stickerPath.isEmpty() && QFileInfo::exists(stickerPath)) {
        return stickerPath;
    }
    const QVariantMap thumbnailFile = customEmojiThumbnailFileMap(sticker);
    const QString thumbnailPath = thumbnailFile.value("local").toMap().value("path").toString();
    if (!thumbnailPath.isEmpty() && QFileInfo::exists(thumbnailPath)) {
        return thumbnailPath;
    }
    if (!supportsInlineSticker) {
        return QString();
    }
    if (!stickerPath.isEmpty() && QFileInfo::exists(stickerPath)) {
        return stickerPath;
    }
    return QString();
}
static QString customEmojiFallbackFromSticker(const QVariantMap &sticker)
{
    const QString emoji = sticker.value("emoji").toString();
    if (!emoji.isEmpty()) {
        return emoji;
    }
    return QStringLiteral("⬜");
}

QVariantMap TDLibWrapper::newSendMessageRequest(qlonglong chatId, qlonglong replyToMessageId)
{
    QVariantMap request;
    request.insert(_TYPE, "sendMessage");
    request.insert(CHAT_ID, chatId);
    if (currentMessageThreadId && currentMessageThreadId != 1) {
        if (currentChatIsForum) {
            QVariantMap topicId;
            topicId.insert("@type", "messageTopicForum");
            topicId.insert("forum_topic_id", (int)currentMessageThreadId);
            request.insert("topic_id", topicId);
        } else if (!replyToMessageId) {
            // Discussion thread di canale: il commento deve essere reply al root del thread.
            replyToMessageId = currentMessageThreadId;
        }
        request.insert("message_thread_id", currentMessageThreadId);
    }
    if (replyToMessageId) {
        QVariantMap replyTo;
        replyTo.insert(_TYPE, TYPE_INPUT_MESSAGE_REPLY_TO_MESSAGE);
        replyTo.insert(MESSAGE_ID, replyToMessageId);
        applyPendingReplyQuote(replyTo);
        request.insert(REPLY_TO, replyTo);
    } else {
        // Nessuna reply: scarta comunque la quote pendente per non farla
        // sfuggire al messaggio successivo (consumo one-shot, come lo scheduling).
        pendingReplyQuoteSet = false;
        pendingReplyQuoteText.clear();
        pendingReplyQuotePosition = -1;
    }
    applyPendingScheduling(request);
    return request;
}

void TDLibWrapper::setPendingReplyQuote(const QString &text, int position)
{
    pendingReplyQuoteText = text;
    pendingReplyQuotePosition = position;
    pendingReplyQuoteSet = !text.isEmpty();
}

void TDLibWrapper::applyPendingReplyQuote(QVariantMap &replyTo)
{
    if (!pendingReplyQuoteSet) {
        return;
    }
    QVariantMap formattedText;
    formattedText.insert(_TYPE, "formattedText");
    formattedText.insert("text", pendingReplyQuoteText);
    formattedText.insert("entities", QVariantList());
    QVariantMap quote;
    quote.insert(_TYPE, "inputTextQuote");
    quote.insert("text", formattedText);
    if (pendingReplyQuotePosition >= 0) {
        // #20: il campo di inputTextQuote si chiama "position" (td_api.tl: inputTextQuote
        // text:formattedText position:int32). "quote_position" esiste in TDLib, ma e' un
        // parametro della funzione searchQuote: dentro la quote veniva ignorato in
        // silenzio => la posizione calcolata non arrivava mai e valeva 0, e una porzione
        // ripetuta nel messaggio finiva evidenziata sull'occorrenza sbagliata.
        quote.insert("position", pendingReplyQuotePosition);
    }
    replyTo.insert("quote", quote);
    // Consumo one-shot: la quote vale solo per questo invio.
    pendingReplyQuoteSet = false;
    pendingReplyQuoteText.clear();
    pendingReplyQuotePosition = -1;
}

void TDLibWrapper::applyPendingScheduling(QVariantMap &request)
{
    if (pendingScheduledSendDate <= 0) {
        return;
    }
    QVariantMap schedulingState;
    schedulingState.insert(_TYPE, "messageSchedulingStateSendAtDate");
    schedulingState.insert("send_date", pendingScheduledSendDate);
    QVariantMap options = request.value("options").toMap();
    options.insert(_TYPE, "messageSendOptions");
    options.insert("scheduling_state", schedulingState);
    request.insert("options", options);
    pendingScheduledSendDate = 0;
}

void TDLibWrapper::translateText(const QString &text, const QString &toLanguageCode)
{
    LOG("Translating text to" << toLanguageCode);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "translateText");
    QVariantMap formattedText;
    formattedText.insert(_TYPE, "formattedText");
    formattedText.insert("text", text);
    formattedText.insert("entities", QVariantList());
    requestObject.insert("text", formattedText);
    requestObject.insert("to_language_code", toLanguageCode);
    requestObject.insert(_EXTRA, QString("translateText:%1").arg(toLanguageCode));
    this->sendRequest(requestObject);
}

void TDLibWrapper::translateMessageText(qlonglong chatId, qlonglong messageId, const QString &toLanguageCode)
{
    LOG("Translating message" << messageId << "to" << toLanguageCode);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "translateMessageText");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("message_id", messageId);
    requestObject.insert("to_language_code", toLanguageCode);
    requestObject.insert(_EXTRA, QString("translateMessage:%1:%2").arg(chatId).arg(messageId));
    this->sendRequest(requestObject);
}

// 4.1 #3: gli articoli (messageRichMessage) non hanno content.text: translateMessageText
// non li traduce. translateMessageRichMessage restituisce un richMessage coi blocchi tradotti.
void TDLibWrapper::translateMessageRichMessage(qlonglong chatId, qlonglong messageId, const QString &toLanguageCode)
{
    LOG("Translating rich message" << messageId << "to" << toLanguageCode);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "translateMessageRichMessage");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("message_id", messageId);
    requestObject.insert("to_language_code", toLanguageCode);
    requestObject.insert(_EXTRA, QString("translateRichMessage:%1:%2").arg(chatId).arg(messageId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::translateChatMessage(qlonglong chatId, qlonglong messageId, const QString &toLanguageCode)
{
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "translateMessageText");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("message_id", messageId);
    requestObject.insert("to_language_code", toLanguageCode);
    requestObject.insert(_EXTRA, QString("translateChat:%1:%2").arg(chatId).arg(messageId));
    this->sendRequest(requestObject);
}

// «Nascondi» della barra di traduzione: salvato sul server (vale su tutti i dispositivi).
void TDLibWrapper::toggleChatIsTranslatable(qlonglong chatId, bool isTranslatable)
{
    LOG("Toggle chat is translatable" << chatId << isTranslatable);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "toggleChatIsTranslatable");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("is_translatable", isTranslatable);
    requestObject.insert(_EXTRA, QString("toggleChatIsTranslatable:%1").arg(chatId));
    this->sendRequest(requestObject);
}

// 4.1 #6, Editor IA (Premium: premiumFeatureTextComposition). Testo semplice, senza
// entita', come translateText. translateToLanguageCode vuoto = stessa lingua;
// styleName vuoto = nessuno stile (solo traduzione).
void TDLibWrapper::composeTextWithAi(const QString &requestId, const QString &text, const QString &translateToLanguageCode, const QString &styleName, bool addEmojis)
{
    LOG("Composing text with AI, style" << styleName << "to" << translateToLanguageCode);
    QVariantMap formattedText;
    formattedText.insert(_TYPE, "formattedText");
    formattedText.insert("text", text);
    formattedText.insert("entities", QVariantList());
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "composeTextWithAi");
    requestObject.insert("text", formattedText);
    requestObject.insert("translate_to_language_code", translateToLanguageCode);
    requestObject.insert("style_name", styleName);
    requestObject.insert("add_emojis", addEmojis);
    requestObject.insert(_EXTRA, QString("aiCompose:%1").arg(requestId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::fixTextWithAi(const QString &requestId, const QString &text)
{
    LOG("Fixing text with AI");
    QVariantMap formattedText;
    formattedText.insert(_TYPE, "formattedText");
    formattedText.insert("text", text);
    formattedText.insert("entities", QVariantList());
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "fixTextWithAi");
    requestObject.insert("text", formattedText);
    requestObject.insert(_EXTRA, QString("aiFix:%1").arg(requestId));
    this->sendRequest(requestObject);
}

QVariantList TDLibWrapper::getTextCompositionStyles() const
{
    return textCompositionStyles;
}

void TDLibWrapper::createTextCompositionStyle(const QString &title, const QString &customEmojiId, const QString &prompt, bool showCreator)
{
    LOG("Creating text composition style" << title);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "createTextCompositionStyle");
    requestObject.insert("title", title);
    requestObject.insert("custom_emoji_id", customEmojiId.isEmpty() ? QString("0") : customEmojiId);
    requestObject.insert("prompt", prompt);
    requestObject.insert("show_creator", showCreator);
    requestObject.insert(_EXTRA, QString("createTextCompositionStyle"));
    this->sendRequest(requestObject);
}

void TDLibWrapper::deleteTextCompositionStyle(const QString &name)
{
    LOG("Deleting text composition style" << name);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "deleteTextCompositionStyle");
    requestObject.insert("name", name);
    requestObject.insert(_EXTRA, QString("deleteTextCompositionStyle:%1").arg(name));
    this->sendRequest(requestObject);
}

void TDLibWrapper::searchTextCompositionStyle(const QString &name)
{
    LOG("Searching text composition style" << name);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "searchTextCompositionStyle");
    requestObject.insert("name", name);
    requestObject.insert(_EXTRA, QString("searchTextCompositionStyle:%1").arg(name));
    this->sendRequest(requestObject);
}

void TDLibWrapper::addTextCompositionStyle(const QString &name)
{
    LOG("Adding text composition style" << name);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "addTextCompositionStyle");
    requestObject.insert("name", name);
    requestObject.insert(_EXTRA, QString("addTextCompositionStyle:%1").arg(name));
    this->sendRequest(requestObject);
}

void TDLibWrapper::removeTextCompositionStyle(const QString &name)
{
    LOG("Removing text composition style" << name);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "removeTextCompositionStyle");
    requestObject.insert("name", name);
    requestObject.insert(_EXTRA, QString("removeTextCompositionStyle:%1").arg(name));
    this->sendRequest(requestObject);
}

void TDLibWrapper::getMessageProperties(qlonglong chatId, qlonglong messageId)
{
    LOG("Getting message properties" << chatId << messageId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getMessageProperties");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    requestObject.insert(_EXTRA, QString("messageProperties:%1:%2").arg(chatId).arg(messageId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::sendTextMessage(qlonglong chatId, const QString &message, qlonglong replyToMessageId)
{
    LOG("Sending text message" << chatId << message << replyToMessageId);
    QVariantMap requestObject(newSendMessageRequest(chatId, replyToMessageId));
    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessageText");
    inputMessageContent.insert("text", formattedTextFromMessage(message));
    inputMessageContent.insert("disable_web_page_preview", false);
    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::editMessageTextWithEntities(const QString &chatId, const QString &messageId, const QString &message, const QVariantList &messageEntities)
{
    LOG("Editing message text with custom emojis" << chatId << messageId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "editMessageText");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessageText");
    inputMessageContent.insert("text", formattedTextFromMessage(message, messageEntities));
    inputMessageContent.insert("disable_web_page_preview", false);
    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::editMessageCaption(const QString &chatId, const QString &messageId, const QString &caption)
{
    LOG("Editing message caption" << chatId << messageId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "editMessageCaption");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    requestObject.insert("caption", formattedTextFromMessage(caption));
    this->sendRequest(requestObject);
}

void TDLibWrapper::editMessageCaptionWithEntities(const QString &chatId, const QString &messageId, const QString &caption, const QVariantList &messageEntities)
{
    LOG("Editing message caption with custom emojis" << chatId << messageId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "editMessageCaption");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    requestObject.insert("caption", formattedTextFromMessage(caption, messageEntities));
    this->sendRequest(requestObject);
}

// Da TDLib 1.8.67 i contenuti media non sono piu' piatti: il file e i suoi
// metadati (miniatura, durata, dimensioni) stanno in un oggetto proprio
// (inputPhoto, inputVideo, inputAnimation, inputDocument, inputSticker,
// inputVoiceNote), e inputMessage* porta solo quello + didascalia e opzioni.
static QVariantMap inputFileLocal(const QString &path)
{
    QVariantMap inputFile;
    inputFile.insert(_TYPE, "inputFileLocal");
    inputFile.insert("path", path);
    return inputFile;
}

static QVariantMap inputFileRemote(const QString &remoteId)
{
    QVariantMap inputFile;
    inputFile.insert(_TYPE, "inputFileRemote");
    inputFile.insert(ID, remoteId);
    return inputFile;
}

static QVariantMap inputMedia(const QString &type, const QString &fileField, const QVariantMap &inputFile)
{
    QVariantMap media;
    media.insert(_TYPE, type);
    media.insert(fileField, inputFile);
    return media;
}

void TDLibWrapper::sendPhotoMessage(qlonglong chatId, const QString &filePath, const QString &message, qlonglong replyToMessageId)
{
    LOG("Sending photo message" << chatId << filePath << message << replyToMessageId);
    QVariantMap requestObject(newSendMessageRequest(chatId, replyToMessageId));
    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessagePhoto");

    inputMessageContent.insert("caption", formattedTextFromMessage(message));
    inputMessageContent.insert("photo", inputMedia("inputPhoto", "photo", inputFileLocal(filePath)));

    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::sendPhotoAlbum(qlonglong chatId, const QStringList &filePaths, const QString &caption, qlonglong replyToMessageId)
{
    LOG("Sending photo album" << chatId << filePaths.size() << caption << replyToMessageId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "sendMessageAlbum");
    requestObject.insert(CHAT_ID, chatId);
    if (currentMessageThreadId && currentMessageThreadId != 1) {
        if (currentChatIsForum) {
            QVariantMap topicId;
            topicId.insert(_TYPE, "messageTopicForum");
            topicId.insert("forum_topic_id", (int)currentMessageThreadId);
            requestObject.insert("topic_id", topicId);
        } else if (!replyToMessageId) {
            replyToMessageId = currentMessageThreadId;
        }
        requestObject.insert("message_thread_id", currentMessageThreadId);
    }
    if (replyToMessageId) {
        QVariantMap replyTo;
        replyTo.insert(_TYPE, TYPE_INPUT_MESSAGE_REPLY_TO_MESSAGE);
        replyTo.insert(MESSAGE_ID, replyToMessageId);
        applyPendingReplyQuote(replyTo);
        requestObject.insert(REPLY_TO, replyTo);
    } else {
        pendingReplyQuoteSet = false;
        pendingReplyQuoteText.clear();
        pendingReplyQuotePosition = -1;
    }
    QVariantList inputMessageContents;
    const int maxAlbumSize = 10;
    const int count = qMin(filePaths.size(), maxAlbumSize);
    for (int i = 0; i < count; ++i) {
        QVariantMap content;
        content.insert(_TYPE, "inputMessagePhoto");
        content.insert("photo", inputMedia("inputPhoto", "photo", inputFileLocal(filePaths.at(i))));
        if (i == 0 && !caption.isEmpty()) {
            content.insert("caption", formattedTextFromMessage(caption));
        }
        inputMessageContents.append(content);
    }
    requestObject.insert("input_message_contents", inputMessageContents);
    applyPendingScheduling(requestObject);
    this->sendRequest(requestObject);
}

void TDLibWrapper::sendVideoMessage(qlonglong chatId, const QString &filePath, const QString &message, qlonglong replyToMessageId, int duration, int width, int height, const QString &thumbnailPath, int thumbnailWidth, int thumbnailHeight)
{
    LOG("Sending video message" << chatId << filePath << message << replyToMessageId << duration << width << height << thumbnailPath);
    QVariantMap requestObject(newSendMessageRequest(chatId, replyToMessageId));
    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessageVideo");
    inputMessageContent.insert("caption", formattedTextFromMessage(message));
    QVariantMap inputVideo(inputMedia("inputVideo", "video", inputFileLocal(filePath)));
    // Metadati sondati lato QML (videoTranscoder.probeVideo, ffmpeg software).
    // Senza, TDLib salva il video con duration=0 e dimensioni placeholder (320x320).
    if (duration > 0) {
        inputVideo.insert("duration", duration);
    }
    if (width > 0 && height > 0) {
        inputVideo.insert("width", width);
        inputVideo.insert("height", height);
    }
    inputVideo.insert("supports_streaming", true);
    // Anteprima: il server Telegram NON genera la thumbnail per i video caricati
    // senza, quindi la estraiamo noi (videoTranscoder.extractThumbnail) e la
    // alleghiamo come inputThumbnail, come fanno i client ufficiali.
    if (!thumbnailPath.isEmpty()) {
        QVariantMap thumbnail;
        thumbnail.insert(_TYPE, "inputThumbnail");
        thumbnail.insert("thumbnail", inputFileLocal(thumbnailPath));
        if (thumbnailWidth > 0 && thumbnailHeight > 0) {
            thumbnail.insert("width", thumbnailWidth);
            thumbnail.insert("height", thumbnailHeight);
        }
        inputVideo.insert("thumbnail", thumbnail);
    }
    inputMessageContent.insert("video", inputVideo);

    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::sendDocumentMessage(qlonglong chatId, const QString &filePath, const QString &message, qlonglong replyToMessageId)
{
    LOG("Sending document message" << chatId << filePath << message << replyToMessageId);
    QVariantMap requestObject(newSendMessageRequest(chatId, replyToMessageId));
    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessageDocument");
    inputMessageContent.insert("caption", formattedTextFromMessage(message));
    inputMessageContent.insert("document", inputMedia("inputDocument", "document", inputFileLocal(filePath)));

    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::sendAnimationMessage(qlonglong chatId, const QString &filePath, const QString &message, qlonglong replyToMessageId, int duration, int width, int height)
{
    // Le GIF vanno inviate come inputMessageAnimation (non inputMessagePhoto/Document),
    // altrimenti arrivano come immagine STATICA. Telegram converte la GIF in MP4
    // animato lato server; durata/dimensioni sono opzionali ma aiutano l'anteprima.
    LOG("Sending animation message" << chatId << filePath << message << replyToMessageId);
    QVariantMap requestObject(newSendMessageRequest(chatId, replyToMessageId));
    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessageAnimation");
    inputMessageContent.insert("caption", formattedTextFromMessage(message));
    QVariantMap inputAnimation(inputMedia("inputAnimation", "animation", inputFileLocal(filePath)));
    if (duration > 0) {
        inputAnimation.insert("duration", duration);
    }
    if (width > 0 && height > 0) {
        inputAnimation.insert("width", width);
        inputAnimation.insert("height", height);
    }
    inputMessageContent.insert("animation", inputAnimation);

    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::sendVoiceNoteMessage(qlonglong chatId, const QString &filePath, const QString &message, qlonglong replyToMessageId, int duration)
{
    LOG("Sending voice note message" << chatId << filePath << message << replyToMessageId);
    QVariantMap requestObject(newSendMessageRequest(chatId, replyToMessageId));
    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessageVoiceNote");
    inputMessageContent.insert("caption", formattedTextFromMessage(message));
    QVariantMap inputVoiceNote(inputMedia("inputVoiceNote", "voice_note", inputFileLocal(filePath)));
    if (duration > 0) {
        inputVoiceNote.insert("duration", duration);
    }
    inputMessageContent.insert("voice_note", inputVoiceNote);

    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::sendVideoNoteMessage(qlonglong chatId, const QString &filePath, qlonglong replyToMessageId, int duration, int length, const QString &thumbnailPath)
{
    LOG("Sending video note message" << chatId << filePath << replyToMessageId << duration << length);
    QVariantMap requestObject(newSendMessageRequest(chatId, replyToMessageId));
    QVariantMap inputVideoNote(inputMedia("inputVideoNote", "video_note", inputFileLocal(filePath)));
    inputVideoNote.insert("duration", duration);
    inputVideoNote.insert("length", length);
    if (QFileInfo::exists(thumbnailPath)) {
        QVariantMap thumbnail;
        thumbnail.insert(_TYPE, "inputThumbnail");
        thumbnail.insert("thumbnail", inputFileLocal(thumbnailPath));
        thumbnail.insert("width", length);
        thumbnail.insert("height", length);
        inputVideoNote.insert("thumbnail", thumbnail);
    }
    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessageVideoNote");
    inputMessageContent.insert("video_note", inputVideoNote);
    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::sendLocationMessage(qlonglong chatId, double latitude, double longitude, double horizontalAccuracy, qlonglong replyToMessageId)
{
    LOG("Sending location message" << chatId << latitude << longitude << horizontalAccuracy << replyToMessageId);
    QVariantMap requestObject(newSendMessageRequest(chatId, replyToMessageId));
    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessageLocation");

    QVariantMap location;
    location.insert("latitude", latitude);
    location.insert("longitude", longitude);
    location.insert("horizontal_accuracy", horizontalAccuracy);
    location.insert(_TYPE, "location");
    inputMessageContent.insert("location", location);

    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::sendLiveLocationMessage(qlonglong chatId, double latitude, double longitude, double horizontalAccuracy, int livePeriod, qlonglong replyToMessageId)
{
    LOG("Sending LIVE location message" << chatId << latitude << longitude << horizontalAccuracy << livePeriod << replyToMessageId);
    QVariantMap requestObject(newSendMessageRequest(chatId, replyToMessageId));
    QVariantMap inputMessageContent;
    // Da TDLib 1.8.67 la posizione live e' un tipo a se' (inputMessageLiveLocation),
    // con posizione e durata dentro un liveLocation.
    inputMessageContent.insert(_TYPE, "inputMessageLiveLocation");

    QVariantMap location;
    location.insert("latitude", latitude);
    location.insert("longitude", longitude);
    location.insert("horizontal_accuracy", horizontalAccuracy);
    location.insert(_TYPE, "location");
    QVariantMap liveLocation;
    liveLocation.insert(_TYPE, "liveLocation");
    liveLocation.insert("location", location);
    // Telegram accetta live_period 60..86400 (oltre = "indefinito" 0x7FFFFFFF).
    liveLocation.insert("live_period", livePeriod);
    liveLocation.insert("heading", 0);
    liveLocation.insert("proximity_alert_radius", 0);
    inputMessageContent.insert("location", liveLocation);

    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::editLiveLocationMessage(qlonglong chatId, qlonglong messageId, double latitude, double longitude, double horizontalAccuracy)
{
    LOG("Editing LIVE location message" << chatId << messageId << latitude << longitude);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "editMessageLiveLocation");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);

    QVariantMap location;
    location.insert("latitude", latitude);
    location.insert("longitude", longitude);
    location.insert("horizontal_accuracy", horizontalAccuracy);
    location.insert(_TYPE, "location");
    QVariantMap liveLocation;
    liveLocation.insert(_TYPE, "liveLocation");
    liveLocation.insert("location", location);
    // live_period 0 = mantieni quello del messaggio; heading/proximity invariati.
    liveLocation.insert("live_period", 0);
    liveLocation.insert("heading", 0);
    liveLocation.insert("proximity_alert_radius", 0);
    requestObject.insert("location", liveLocation);

    this->sendRequest(requestObject);
}

void TDLibWrapper::stopLiveLocationMessage(qlonglong chatId, qlonglong messageId)
{
    LOG("Stopping LIVE location message" << chatId << messageId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "editMessageLiveLocation");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    // location assente/null = TDLib interrompe la condivisione live.

    this->sendRequest(requestObject);
}

void TDLibWrapper::sendContactMessage(qlonglong chatId, const QString &firstName, const QString &lastName, const QString &phoneNumber, qlonglong replyToMessageId)
{
    LOG("Sending contact message" << chatId << firstName << lastName << phoneNumber << replyToMessageId);
    QVariantMap requestObject(newSendMessageRequest(chatId, replyToMessageId));
    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessageContact");

    QVariantMap contact;
    contact.insert(_TYPE, "contact");
    contact.insert("phone_number", phoneNumber);
    contact.insert("first_name", firstName);
    contact.insert("last_name", lastName);
    contact.insert("vcard", QString());
    contact.insert("user_id", 0);
    inputMessageContent.insert("contact", contact);

    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::sendStickerMessage(qlonglong chatId, const QString &fileId, qlonglong replyToMessageId)
{
    if (fileId.isEmpty()) {
        WARN("Sending sticker message aborted: empty sticker remote ID");
        return;
    }
    LOG("Sending sticker message" << chatId << fileId << replyToMessageId);
    QVariantMap requestObject(newSendMessageRequest(chatId, replyToMessageId));
    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessageSticker");

    inputMessageContent.insert("sticker", inputMedia("inputSticker", "sticker", inputFileRemote(fileId)));

    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::sendSavedAnimation(qlonglong chatId, const QString &fileId, qlonglong replyToMessageId)
{
    if (fileId.isEmpty()) {
        WARN("Sending saved animation aborted: empty animation remote ID");
        return;
    }
    LOG("Sending saved animation (GIF)" << chatId << fileId << replyToMessageId);
    // Le GIF salvate hanno già un file remoto: si re-inviano via inputFileRemote
    // (nessun upload), a differenza di sendAnimationMessage che vuole un path locale.
    QVariantMap requestObject(newSendMessageRequest(chatId, replyToMessageId));
    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessageAnimation");

    inputMessageContent.insert("animation", inputMedia("inputAnimation", "animation", inputFileRemote(fileId)));

    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

static QVariantMap inputRichMessageContent(const QVariantList &blocks)
{
    QVariantMap source;
    source.insert(_TYPE, "richMessageSourceBlocks");
    source.insert("blocks", blocks);
    QVariantMap richMessage;
    richMessage.insert(_TYPE, "inputRichMessage");
    richMessage.insert("source", source);
    richMessage.insert("is_rtl", false);
    // il server riconosce da se' URL, email, hashtag... nel testo dei blocchi
    richMessage.insert("detect_automatic_blocks", true);
    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessageRichMessage");
    inputMessageContent.insert("message", richMessage);
    inputMessageContent.insert("clear_draft", true);
    return inputMessageContent;
}

void TDLibWrapper::sendRichMessage(qlonglong chatId, const QVariantList &blocks, qlonglong replyToMessageId)
{
    LOG("Sending rich message" << chatId << blocks.size() << "blocks" << replyToMessageId);
    QVariantMap requestObject(newSendMessageRequest(chatId, replyToMessageId));
    requestObject.insert("input_message_content", inputRichMessageContent(blocks));
    this->sendRequest(requestObject);
}

// editMessageText accetta anche inputMessageRichMessage (TDLib 1.8.67): un
// articolo si modifica rimandandolo intero.
void TDLibWrapper::editRichMessage(const QString &chatId, const QString &messageId, const QVariantList &blocks)
{
    LOG("Editing rich message" << chatId << messageId << blocks.size() << "blocks");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "editMessageText");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    requestObject.insert("input_message_content", inputRichMessageContent(blocks));
    this->sendRequest(requestObject);
}

void TDLibWrapper::sendPollMessage(qlonglong chatId, const QString &question, const QVariantList &options, bool anonymous, int correctOption, bool multiple, const QString &explanation, qlonglong replyToMessageId)
{
    LOG("Sending poll message" << chatId << question << replyToMessageId);
    QVariantMap requestObject(newSendMessageRequest(chatId, replyToMessageId));
    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessagePoll");

    QVariantMap formattedQuestion;
    formattedQuestion.insert(_TYPE, "formattedText");
    formattedQuestion.insert("text", question);

    QVariantList pollOptions;
    for (const QVariant &option : options) {
        QVariantMap optionText;
        optionText.insert(_TYPE, "formattedText");
        optionText.insert("text", option.toString());
        QVariantMap inputPollOption;
        inputPollOption.insert(_TYPE, "inputPollOption");
        inputPollOption.insert("text", optionText);
        pollOptions.append(inputPollOption);
    }

    QVariantMap pollType;
    if(correctOption > -1) {
        pollType.insert(_TYPE, "inputPollTypeQuiz");
        QVariantList correctOptionIds;
        correctOptionIds.append(correctOption);
        pollType.insert("correct_option_ids", correctOptionIds);
        if(!explanation.isEmpty()) {
            QVariantMap formattedExplanation;
            formattedExplanation.insert(_TYPE, "formattedText");
            formattedExplanation.insert("text", explanation);
            pollType.insert("explanation", formattedExplanation);
        }
    } else {
        pollType.insert(_TYPE, "inputPollTypeRegular");
    }

    inputMessageContent.insert(TYPE, pollType);
    inputMessageContent.insert("question", formattedQuestion);
    inputMessageContent.insert("options", pollOptions);
    inputMessageContent.insert("is_anonymous", anonymous);
    inputMessageContent.insert("allows_multiple_answers", multiple);
    if (correctOption <= -1) {
        inputMessageContent.insert("allows_revoting", true);
    }

    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::forwardMessages(const QString &chatId, const QString &fromChatId, const QVariantList &messageIds, bool sendCopy, bool removeCaption)
{
    LOG("Forwarding messages" << chatId << fromChatId << messageIds);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "forwardMessages");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("from_chat_id", fromChatId);
    requestObject.insert("message_ids", messageIds);
    requestObject.insert("send_copy", sendCopy);
    requestObject.insert("remove_caption", removeCaption);

    this->sendRequest(requestObject);
}

void TDLibWrapper::getMessage(qlonglong chatId, qlonglong messageId)
{
    LOG("Retrieving message" << chatId << messageId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getMessage");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    requestObject.insert(_EXTRA, QString("getMessage:%1:%2").arg(chatId).arg(messageId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::recognizeSpeech(qlonglong chatId, qlonglong messageId)
{
    // Trascrizione vocale (Premium): il risultato arriva via updateMessageContent
    // come voice_note.speech_recognition_result (Pending -> Text/Error).
    LOG("Recognizing speech" << chatId << messageId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "recognizeSpeech");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getMessageLinkInfo(const QString &url, const QString &extra)
{
    LOG("Retrieving message link info" << url << extra);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getMessageLinkInfo");
    requestObject.insert("url", url);
    if (extra == "") {
        requestObject.insert(_EXTRA, url);
    } else {
        requestObject.insert(_EXTRA, url + "|" + extra);
    }

    this->sendRequest(requestObject);
}

void TDLibWrapper::getExternalLinkInfo(const QString &url, const QString &extra)
{
    LOG("Retrieving external link info" << url << extra);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getExternalLinkInfo");
    requestObject.insert("url", url);
    if (extra == "") {
        requestObject.insert(_EXTRA, url);
    } else {
        requestObject.insert(_EXTRA, url + "|" + extra);
    }

    this->sendRequest(requestObject);
}

void TDLibWrapper::getCallbackQueryAnswer(const QString &chatId, const QString &messageId, const QVariantMap &payload)
{
    LOG("Getting Callback Query Answer" << chatId << messageId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getCallbackQueryAnswer");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    requestObject.insert("payload", payload);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getChatPinnedMessage(qlonglong chatId)
{
    LOG("Retrieving pinned message" << chatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getChatPinnedMessage");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(_EXTRA, "getChatPinnedMessage:" + QString::number(chatId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::getChatSponsoredMessage(qlonglong chatId)
{
    LOG("Retrieving sponsored message" << chatId);
    QVariantMap requestObject;
    // getChatSponsoredMessage has been replaced with getChatSponsoredMessages
    // between 1.8.7 and 1.8.8
    // See https://github.com/tdlib/td/commit/ec1310a
    requestObject.insert(_TYPE, QString((versionNumber > VERSION_NUMBER(1,8,7)) ?
        "getChatSponsoredMessages" : "getChatSponsoredMessage"));
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(_EXTRA, chatId); // see TDLibReceiver::processSponsoredMessage
    this->sendRequest(requestObject);
}

void TDLibWrapper::setOptionInteger(const QString &optionName, int optionValue)
{
    LOG("Setting integer option" << optionName << optionValue);
    setOption(optionName, "optionValueInteger", optionValue);
}

void TDLibWrapper::setOptionBoolean(const QString &optionName, bool optionValue)
{
    LOG("Setting boolean option" << optionName << optionValue);
    setOption(optionName, "optionValueBoolean", optionValue);
}

void TDLibWrapper::setOption(const QString &name, const QString &type, const QVariant &value)
{
    QVariantMap optionValue;
    optionValue.insert(_TYPE, type);
    optionValue.insert(VALUE, value);
    QVariantMap request;
    request.insert(_TYPE, "setOption");
    request.insert("name", name);
    request.insert(VALUE, optionValue);
    sendRequest(request);
}

void TDLibWrapper::setChatNotificationSettings(const QString &chatId, const QVariantMap &notificationSettings)
{
    LOG("Notification settings for chat " << chatId << notificationSettings);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setChatNotificationSettings");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("notification_settings", notificationSettings);
    this->sendRequest(requestObject);
}

void TDLibWrapper::editMessageText(const QString &chatId, const QString &messageId, const QString &message)
{
    LOG("Editing message text" << chatId << messageId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "editMessageText");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessageText");
    inputMessageContent.insert("text", formattedTextFromMessage(message));
    inputMessageContent.insert("disable_web_page_preview", false);
    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::sendTextMessageWithEntities(qlonglong chatId, const QString &message, const QVariantList &messageEntities, qlonglong replyToMessageId)
{
    LOG("Sending text message with custom emojis" << chatId << message << replyToMessageId);
    QVariantMap requestObject(newSendMessageRequest(chatId, replyToMessageId));
    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessageText");
    inputMessageContent.insert("text", formattedTextFromMessage(message, messageEntities));
    inputMessageContent.insert("disable_web_page_preview", false);
    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::deleteMessages(const QString &chatId, const QVariantList messageIds, bool revoke)
{
    LOG("Deleting some messages" << chatId << messageIds << "revoke:" << revoke);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "deleteMessages");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("message_ids", messageIds);
    // revoke=true → "per tutti" (rimuove anche per gli altri); false → "solo per me".
    requestObject.insert("revoke", revoke);
    this->sendRequest(requestObject);
}
void TDLibWrapper::deleteChatMessagesBySender(qlonglong chatId, qlonglong senderUserId)
{
    LOG("Deleting chat messages by sender" << chatId << senderUserId);
    QVariantMap senderId;
    senderId.insert(_TYPE, "messageSenderUser");
    senderId.insert("user_id", senderUserId);

    QVariantMap requestObject;
    requestObject.insert(_TYPE, "deleteChatMessagesBySender");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("sender_id", senderId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::banChatMember(qlonglong chatId, qlonglong userId, qlonglong bannedUntilDate)
{
    LOG("Banning chat member" << chatId << userId << bannedUntilDate);
    QVariantMap memberId;
    memberId.insert(_TYPE, "messageSenderUser");
    memberId.insert("user_id", userId);

    QVariantMap bannedStatus;
    bannedStatus.insert(_TYPE, "chatMemberStatusBanned");
    bannedStatus.insert("banned_until_date", bannedUntilDate);

    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setChatMemberStatus");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("member_id", memberId);
    requestObject.insert("status", bannedStatus);
    this->sendRequest(requestObject);
}

void TDLibWrapper::unbanChatMember(qlonglong chatId, qlonglong userId)
{
    LOG("Unbanning chat member" << chatId << userId);
    QVariantMap memberId;
    memberId.insert(_TYPE, "messageSenderUser");
    memberId.insert("user_id", userId);

    QVariantMap leftStatus;
    leftStatus.insert(_TYPE, "chatMemberStatusLeft");

    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setChatMemberStatus");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("member_id", memberId);
    requestObject.insert("status", leftStatus);
    requestObject.insert(_EXTRA, QString("unbanChatMember:%1:%2").arg(chatId).arg(userId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::reportChatSpam(qlonglong chatId, const QVariantList &messageIds)
{
    LOG("Reporting chat spam" << chatId << messageIds);
    QVariantMap reason;
    reason.insert(_TYPE, "chatReportReasonSpam");

    QVariantMap requestObject;
    requestObject.insert(_TYPE, "reportChat");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("message_ids", messageIds);
    requestObject.insert("reason", reason);
    requestObject.insert("text", "");
    this->sendRequest(requestObject);
}

void TDLibWrapper::getMapThumbnailFile(const QString &chatId, double latitude, double longitude, int width, int height, const QString &extra)
{
    LOG("Getting Map Thumbnail File" << chatId);
    QVariantMap location;
    location.insert("latitude", latitude);
    location.insert("longitude", longitude);
    // ensure dimensions are in bounds (16 - 1024)
    int boundsWidth = std::min(std::max(width, 16), 1024);
    int boundsHeight = std::min(std::max(height, 16), 1024);

    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getMapThumbnailFile");
    requestObject.insert("location", location);
    requestObject.insert("zoom", 17); //13-20
    requestObject.insert("width", boundsWidth);
    requestObject.insert("height", boundsHeight);
    requestObject.insert("scale", 1); // 1-3
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(_EXTRA, extra);

    this->sendRequest(requestObject);
}

void TDLibWrapper::getRecentStickers()
{
    LOG("Retrieving recent stickers");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getRecentStickers");
    this->sendRequest(requestObject);
}

void TDLibWrapper::getSavedAnimations()
{
    LOG("Retrieving saved animations (GIFs)");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getSavedAnimations");
    this->sendRequest(requestObject);
}

void TDLibWrapper::getInstalledStickerSets()
{
    LOG("Retrieving installed sticker sets (regular)");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getInstalledStickerSets");
    QVariantMap stickerType;
    stickerType.insert(_TYPE, "stickerTypeRegular");
    requestObject.insert("sticker_type", stickerType);
    // tag esplicito: in TDLib 1.8.62 sticker_type è obbligatorio e ogni
    // risposta deve essere instradata al tipo corrispondente per non
    // sovrascrivere la lista sbagliata in StickerManager.
    requestObject.insert(_EXTRA, "stickerType:Regular");
    this->sendRequest(requestObject);
}

void TDLibWrapper::getInstalledCustomEmojiSets()
{
    LOG("Retrieving installed custom emoji sets");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getInstalledStickerSets");
    QVariantMap stickerType;
    stickerType.insert(_TYPE, "stickerTypeCustomEmoji");
    requestObject.insert("sticker_type", stickerType);
    requestObject.insert(_EXTRA, "stickerType:CustomEmoji");
    this->sendRequest(requestObject);
}

void TDLibWrapper::getStickerSet(const QString &setId, const QString &expectedType)
{
    LOG("Retrieving sticker set" << setId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getStickerSet");
    requestObject.insert("set_id", setId);
    // Propaghiamo il tipo via @extra ("stickerType:Regular|CustomEmoji"):
    // il receiver lo userà per iniettare sticker_type nel payload nel caso
    // TDLib non lo includa, evitando di lasciare classificare ad euristiche.
    if (expectedType == QLatin1String("stickerTypeCustomEmoji")) {
        requestObject.insert(_EXTRA, QStringLiteral("stickerType:CustomEmoji"));
    } else if (expectedType == QLatin1String("stickerTypeRegular")) {
        requestObject.insert(_EXTRA, QStringLiteral("stickerType:Regular"));
    }
    this->sendRequest(requestObject);
}

void TDLibWrapper::getCustomEmojiStickers(const QVariantList &customEmojiIds, const QString &extra)
{
    QVariantList sanitizedIds;
    QListIterator<QVariant> idsIterator(customEmojiIds);
    while (idsIterator.hasNext()) {
        const QString nextId = idsIterator.next().toString();
        if (!nextId.isEmpty()) {
            sanitizedIds.append(nextId);
        }
    }
    if (sanitizedIds.isEmpty()) {
        return;
    }
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getCustomEmojiStickers");
    requestObject.insert("custom_emoji_ids", sanitizedIds);
    if (!extra.isEmpty()) {
        requestObject.insert(_EXTRA, QString("customEmoji:%1").arg(extra));
    } else {
        requestObject.insert(_EXTRA, QStringLiteral("customEmoji:bulk"));
    }
    this->sendRequest(requestObject);
}

void TDLibWrapper::ensureCustomEmoji(const QString &customEmojiId)
{
    if (customEmojiId.isEmpty()) {
        return;
    }
    const QVariantMap cachedSticker = this->customEmojiById.value(customEmojiId);
    if (!cachedSticker.isEmpty()) {
        const QString assetPath = customEmojiAssetPathFromSticker(cachedSticker);
        if (!assetPath.isEmpty()) {
            return;
        }
        const QVariantMap thumbnailFile = customEmojiThumbnailFileMap(cachedSticker);
        const int thumbnailFileId = thumbnailFile.value(ID).toInt();
        if (thumbnailFileId > 0) {
            this->customEmojiFileIds.insert(thumbnailFileId);
            this->customEmojiByThumbnailFileId.insert(thumbnailFileId, customEmojiId);
            const QVariantMap local = thumbnailFile.value("local").toMap();
            if (!local.value("is_downloading_completed").toBool() && thumbnailFile.value("remote").toMap().value(ID).toString() != QString()) {
                this->downloadFile(thumbnailFileId);
                return;
            }
        }
    }
    if (this->pendingCustomEmojiRequests.contains(customEmojiId)) {
        return;
    }
    this->pendingCustomEmojiRequests.insert(customEmojiId);
    QVariantList customEmojiIds;
    customEmojiIds.append(customEmojiId);
    this->getCustomEmojiStickers(customEmojiIds, customEmojiId);
}

QString TDLibWrapper::getCustomEmojiPath(const QString &customEmojiId)
{
    if (customEmojiId.isEmpty()) {
        return QString();
    }
    const QVariantMap sticker = this->customEmojiById.value(customEmojiId);
    const QString path = customEmojiAssetPathFromSticker(sticker);
    if (path.isEmpty()) {
        this->ensureCustomEmoji(customEmojiId);
    }
    return path;
}

QString TDLibWrapper::getCustomEmojiFallback(const QString &customEmojiId)
{
    const QVariantMap sticker = this->customEmojiById.value(customEmojiId);
    if (sticker.isEmpty()) {
        return QStringLiteral("⬜");
    }
    return customEmojiFallbackFromSticker(sticker);
}

void TDLibWrapper::cacheCustomEmojiFromSticker(const QVariantMap &sticker)
{
    this->upsertCustomEmojiFromSticker(sticker);
}

bool TDLibWrapper::isCustomEmojiFileId(int fileId) const
{
    return this->customEmojiFileIds.contains(fileId);
}
void TDLibWrapper::getSupergroupMembers(const QString &groupId, int limit, int offset, const QString &filterType, const QString &extra)
{
    LOG("Retrieving SupergroupMembers");
    const QString resolvedFilterType = filterType.isEmpty() ? QStringLiteral("supergroupMembersFilterRecent") : filterType;
    const QString resolvedExtra = extra.isEmpty() ? groupId : extra;
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getSupergroupMembers");
    requestObject.insert(_EXTRA, resolvedExtra);
    requestObject.insert("supergroup_id", groupId);
    QVariantMap filterObject;
    filterObject.insert(_TYPE, resolvedFilterType);
    requestObject.insert("filter", filterObject);
    requestObject.insert("offset", offset);
    requestObject.insert("limit", limit);
    this->sendRequest(requestObject);
}

// Ricerca server-side dei membri di una chat (gruppo basic o supergruppo) usata
// per l'autocomplete delle menzioni @: il filtro chatMembersFilterMention ordina
// i risultati per la menzione e funziona anche sui gruppi grandi (query lato
// server). Risponde via il consueto handler "chatMembers" → chatMembersReceived.
void TDLibWrapper::searchChatMembers(qlonglong chatId, const QString &query, int limit, const QString &extra)
{
    LOG("Searching chat members" << chatId << query);
    const QString resolvedExtra = extra.isEmpty() ? QString::number(chatId) : extra;
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "searchChatMembers");
    requestObject.insert(_EXTRA, resolvedExtra);
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("query", query);
    requestObject.insert("limit", limit > 0 ? limit : 30);
    QVariantMap filterObject;
    filterObject.insert(_TYPE, "chatMembersFilterMention");
    requestObject.insert("filter", filterObject);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getChatEventLog(qlonglong chatId, qlonglong fromEventId, int limit)
{
    LOG("Retrieving chat event log for chat" << chatId << "from event" << fromEventId << "limit" << limit);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getChatEventLog");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("query", "");
    requestObject.insert("from_event_id", fromEventId);
    requestObject.insert("limit", limit > 0 ? limit : 50);
    QVariantMap filters;
    filters.insert(_TYPE, "chatEventLogFilters");
    filters.insert("message_edits", true);
    filters.insert("message_deletions", true);
    filters.insert("message_pins", true);
    filters.insert("member_joins", true);
    filters.insert("member_leaves", true);
    filters.insert("member_invites", true);
    filters.insert("member_promotions", true);
    filters.insert("member_restrictions", true);
    filters.insert("info_changes", true);
    filters.insert("setting_changes", true);
    filters.insert("invite_link_changes", true);
    filters.insert("video_chat_changes", true);
    requestObject.insert("filters", filters);
    requestObject.insert("user_ids", QVariantList());
    requestObject.insert(_EXTRA, QString::number(chatId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::getChatJoinRequests(qlonglong chatId, const QString &inviteLink, const QString &query, const QVariantMap &offsetRequest, int limit)
{
    LOG("Retrieving chat join requests" << chatId << "query:" << query << "limit:" << limit);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getChatJoinRequests");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("invite_link", inviteLink);
    requestObject.insert("query", query);
    if (!offsetRequest.isEmpty()) {
        QVariantMap offset(offsetRequest);
        offset.insert(_TYPE, "chatJoinRequest");
        if (!offset.contains("bio")) {
            offset.insert("bio", "");
        }
        requestObject.insert("offset_request", offset);
    }
    requestObject.insert("limit", limit > 0 ? limit : 50);
    requestObject.insert(_EXTRA, QString::number(chatId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::processChatJoinRequest(qlonglong chatId, qlonglong userId, bool approve)
{
    LOG("Processing chat join request" << chatId << userId << "approve:" << approve);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "processChatJoinRequest");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("user_id", userId);
    requestObject.insert("approve", approve);
    requestObject.insert(_EXTRA, QString("processChatJoinRequest:%1:%2").arg(chatId).arg(userId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::getGroupFullInfo(const QString &groupId, bool isSuperGroup)
{
    LOG("Retrieving GroupFullInfo");
    QVariantMap requestObject;
    if(isSuperGroup) {
        requestObject.insert(_TYPE, "getSupergroupFullInfo");
        requestObject.insert("supergroup_id", groupId);
    } else {
        requestObject.insert(_TYPE, "getBasicGroupFullInfo");
        requestObject.insert("basic_group_id", groupId);
    }
    requestObject.insert(_EXTRA, groupId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getUserFullInfo(const QString &userId)
{
    LOG("Retrieving UserFullInfo" << userId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getUserFullInfo");
    requestObject.insert(_EXTRA, userId);
    requestObject.insert("user_id", userId);
    this->sendRequest(requestObject);
}
void TDLibWrapper::createVoiceCall(const QString &userId, bool isVideo)
{
    const qlonglong callUserId = userId.toLongLong();
    if (callUserId <= 0) {
        LOG("Skipping call creation because user ID is invalid:" << userId);
        return;
    }

    LOG("Creating call for user" << callUserId << "is video call:" << isVideo);

    QVariantMap requestObject;
    requestObject.insert(_TYPE, "createCall");
    requestObject.insert(_EXTRA, QStringLiteral("createCall:%1").arg(callUserId));
    requestObject.insert("user_id", callUserId);
    requestObject.insert("is_video", isVideo);
    requestObject.insert("protocol", buildCallProtocol());
    this->sendRequest(requestObject);
}

void TDLibWrapper::createPrivateChat(const QString &userId, const QString &extra)
{
    LOG("Creating Private Chat");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "createPrivateChat");
    requestObject.insert("user_id", userId);
    requestObject.insert(_EXTRA, extra); //"openDirectly"/"openAndSendStartToBot:[optional parameter]" gets matched in qml
    this->sendRequest(requestObject);
}

void TDLibWrapper::createNewSecretChat(const QString &userId, const QString &extra)
{
    LOG("Creating new secret chat");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "createNewSecretChat");
    requestObject.insert("user_id", userId);
    requestObject.insert(_EXTRA, extra); //"openDirectly" gets matched in qml
    this->sendRequest(requestObject);
}

void TDLibWrapper::createSupergroupChat(const QString &supergroupId, const QString &extra)
{
    LOG("Creating Supergroup Chat");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "createSupergroupChat");
    requestObject.insert("supergroup_id", supergroupId);
    requestObject.insert(_EXTRA, extra); //"openDirectly" gets matched in qml
    this->sendRequest(requestObject);
}

void TDLibWrapper::createBasicGroupChat(const QString &basicGroupId, const QString &extra)
{
    LOG("Creating Basic Group Chat");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "createBasicGroupChat");
    requestObject.insert("basic_group_id", basicGroupId);
    requestObject.insert(_EXTRA, extra); //"openDirectly"/"openAndSend:*" gets matched in qml
    this->sendRequest(requestObject);
}

void TDLibWrapper::getGroupsInCommon(const QString &userId, int limit, int offset)
{
    LOG("Retrieving Groups in Common");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getGroupsInCommon");
    requestObject.insert(_EXTRA, userId);
    requestObject.insert("user_id", userId);
    requestObject.insert("offset", offset);
    requestObject.insert("limit", limit);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getUserProfilePhotos(const QString &userId, int limit, int offset)
{
    LOG("Retrieving User Profile Photos");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getUserProfilePhotos");
    requestObject.insert(_EXTRA, userId);
    requestObject.insert("user_id", userId);
    requestObject.insert("offset", offset);
    requestObject.insert("limit", limit);
    this->sendRequest(requestObject);
}

void TDLibWrapper::setChatPermissions(const QString &chatId, const QVariantMap &chatPermissions)
{
    LOG("Setting Chat Permissions");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setChatPermissions");
    requestObject.insert(_EXTRA, chatId);
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("permissions", chatPermissions);
    this->sendRequest(requestObject);
}

void TDLibWrapper::setChatSlowModeDelay(const QString &chatId, int delay)
{

    LOG("Setting Chat Slow Mode Delay");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setChatSlowModeDelay");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("slow_mode_delay", delay);
    this->sendRequest(requestObject);
}

void TDLibWrapper::setChatDescription(const QString &chatId, const QString &description)
{
    LOG("Setting Chat Description");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setChatDescription");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("description", description);
    this->sendRequest(requestObject);
}

void TDLibWrapper::setChatTitle(const QString &chatId, const QString &title)
{
    LOG("Setting Chat Title");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setChatTitle");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("title", title);
    this->sendRequest(requestObject);
}
void TDLibWrapper::setChatPhoto(const QString &chatId, const QString &filePath)
{
    LOG("Setting Chat Photo" << chatId << filePath);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setChatPhoto");
    requestObject.insert(_EXTRA, QStringLiteral("setChatPhoto:%1").arg(chatId));
    requestObject.insert(CHAT_ID, chatId);
    QVariantMap inputChatPhoto;
    inputChatPhoto.insert(_TYPE, "inputChatPhotoStatic");
    QVariantMap inputFile;
    inputFile.insert(_TYPE, "inputFileLocal");
    inputFile.insert("path", filePath);
    inputChatPhoto.insert("photo", inputFile);
    requestObject.insert("photo", inputChatPhoto);
    this->sendRequest(requestObject);
}

void TDLibWrapper::setChatDiscussionGroup(qlonglong chatId, qlonglong discussionChatId)
{
    LOG("Setting Chat Discussion Group" << chatId << "->" << discussionChatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setChatDiscussionGroup");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("discussion_chat_id", discussionChatId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getSuitableDiscussionChats()
{
    LOG("Getting suitable discussion chats");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getSuitableDiscussionChats");
    requestObject.insert(_EXTRA, "getSuitableDiscussionChats");
    this->sendRequest(requestObject);
}

void TDLibWrapper::getChatStatisticsUrl(qlonglong chatId, bool isDark)
{
    LOG("Getting chat statistics URL" << chatId << isDark);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getChatStatisticsUrl");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("parameters", "");
    requestObject.insert("is_dark", isDark);
    requestObject.insert(_EXTRA, QStringLiteral("getChatStatisticsUrl:%1").arg(chatId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::setChatTheme(qlonglong chatId, const QString &themeName)
{
    LOG("Setting Chat Theme" << chatId << themeName);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setChatTheme");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("theme_name", themeName);
    this->sendRequest(requestObject);
}

QVariantList TDLibWrapper::getAvailableChatThemes() const
{
    return availableChatThemes;
}

void TDLibWrapper::setBio(const QString &bio)
{
    LOG("Setting Bio");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setBio");
    requestObject.insert("bio", bio);
    this->sendRequest(requestObject);
}

void TDLibWrapper::upgradeBasicGroupChatToSupergroupChat(qlonglong chatId)
{
    LOG("Upgrading basic group chat to supergroup chat" << chatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "upgradeBasicGroupChatToSupergroupChat");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(_EXTRA, QStringLiteral("upgradeBasicGroup:%1").arg(chatId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::toggleSupergroupIsAllHistoryAvailable(const QString &groupId, bool isAllHistoryAvailable)
{
    LOG("Toggling SupergroupIsAllHistoryAvailable");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "toggleSupergroupIsAllHistoryAvailable");
    requestObject.insert("supergroup_id", groupId);
    requestObject.insert("is_all_history_available", isAllHistoryAvailable);
    this->sendRequest(requestObject);
}

void TDLibWrapper::setPollAnswer(const QString &chatId, qlonglong messageId, QVariantList optionIds)
{
    LOG("Setting Poll Answer");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setPollAnswer");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    requestObject.insert("option_ids", optionIds);
    this->sendRequest(requestObject);
}

void TDLibWrapper::stopPoll(const QString &chatId, qlonglong messageId)
{
    LOG("Stopping Poll");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "stopPoll");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getPollVoters(const QString &chatId, qlonglong messageId, int optionId, int limit, int offset, const QString &extra)
{
    LOG("Retrieving Poll Voters");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getPollVoters");
    requestObject.insert(_EXTRA, extra);
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    requestObject.insert("option_id", optionId);
    requestObject.insert("offset", offset);
    requestObject.insert("limit", limit); //max 50
    this->sendRequest(requestObject);
}

void TDLibWrapper::searchPublicChat(const QString &userName, bool doOpenOnFound)
{
    LOG("Search public chat" << userName);
    if(doOpenOnFound) {
        this->activeChatSearchName = userName;
    }
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "searchPublicChat");
    requestObject.insert(_EXTRA, "searchPublicChat:"+userName);
    requestObject.insert(USERNAME, userName);
    this->sendRequest(requestObject);
}

void TDLibWrapper::joinChatByInviteLink(const QString &inviteLink)
{
    LOG("Join chat by invite link" << inviteLink);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "joinChatByInviteLink");
    requestObject.insert("invite_link", inviteLink);
    this->joinChatRequested = true;
    this->sendRequest(requestObject);
}

void TDLibWrapper::getDeepLinkInfo(const QString &link)
{
    LOG("Resolving TG deep link" << link);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getDeepLinkInfo");
    requestObject.insert("link", link);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getContacts()
{
    LOG("Retrieving contacts");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getContacts");
    requestObject.insert(_EXTRA, "contactsRequested");
    this->sendRequest(requestObject);
}

void TDLibWrapper::getSecretChat(qlonglong secretChatId)
{
    LOG("Getting detailed information about secret chat" << secretChatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getSecretChat");
    requestObject.insert("secret_chat_id", secretChatId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::closeSecretChat(qlonglong secretChatId)
{
    LOG("Closing secret chat" << secretChatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "closeSecretChat");
    requestObject.insert("secret_chat_id", secretChatId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::importContacts(const QVariantList &contacts)
{
    LOG("Importing contacts");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "importContacts");
    requestObject.insert("contacts", contacts);
    this->sendRequest(requestObject);
}

void TDLibWrapper::searchChatMessages(qlonglong chatId, const QString &query, qlonglong fromMessageId)
{
    LOG("Searching for messages" << chatId << query << fromMessageId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "searchChatMessages");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("query", query);
    requestObject.insert("from_message_id", fromMessageId);
    requestObject.insert("offset", 0);
    requestObject.insert("limit", 50);
    requestObject.insert(_EXTRA, "searchChatMessages");
    this->sendRequest(requestObject);
}

void TDLibWrapper::getPinnedMessages(qlonglong chatId, qlonglong messageThreadId, qlonglong fromMessageId, int limit)
{
    LOG("Retrieving pinned messages" << chatId << "thread:" << messageThreadId << "from:" << fromMessageId << "limit:" << limit);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "searchChatMessages");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("query", "");
    requestObject.insert("from_message_id", fromMessageId);
    requestObject.insert("offset", 0);
    requestObject.insert("limit", limit);
    if (messageThreadId > 0) {
        requestObject.insert("message_thread_id", messageThreadId);
    }
    QVariantMap filter;
    filter.insert(_TYPE, "searchMessagesFilterPinned");
    requestObject.insert("filter", filter);
    requestObject.insert(_EXTRA, QString("getPinnedMessages:%1:%2").arg(chatId).arg(messageThreadId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::searchPublicChats(const QString &query)
{
    LOG("Searching public chats" << query);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "searchPublicChats");
    requestObject.insert("query", query);
    requestObject.insert(_EXTRA, "searchPublicChats");
    this->sendRequest(requestObject);
}

void TDLibWrapper::searchMessages(const QString &query, const QString &offset, int limit)
{
    LOG("Searching messages in all chats" << query << "offset" << offset << "limit" << limit);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "searchMessages");
    requestObject.insert("query", query);
    requestObject.insert("offset", offset);
    requestObject.insert("limit", limit > 0 ? limit : 50);
    requestObject.insert("min_date", 0);
    requestObject.insert("max_date", 0);
    requestObject.insert(_EXTRA, "searchMessages");
    this->sendRequest(requestObject);
}

void TDLibWrapper::searchChatsOnServer(const QString &query, int limit)
{
    LOG("Searching chats on server" << query << "limit" << limit);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "searchChatsOnServer");
    requestObject.insert("query", query);
    requestObject.insert("limit", limit > 0 ? limit : 50);
    requestObject.insert(_EXTRA, "searchChatsOnServer");
    this->sendRequest(requestObject);
}

void TDLibWrapper::searchContacts(const QString &query, int limit)
{
    LOG("Searching contacts" << query << "limit" << limit);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "searchContacts");
    requestObject.insert("query", query);
    requestObject.insert("limit", limit > 0 ? limit : 100);
    requestObject.insert(_EXTRA, "searchContacts");
    this->sendRequest(requestObject);
}

void TDLibWrapper::readAllChatMentions(qlonglong chatId)
{
    LOG("Read all chat mentions" << chatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "readAllChatMentions");
    requestObject.insert(CHAT_ID, chatId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::readAllChatReactions(qlonglong chatId)
{
    LOG("Read all chat reactions" << chatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "readAllChatReactions");
    requestObject.insert(CHAT_ID, chatId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::toggleChatIsMarkedAsUnread(qlonglong chatId, bool isMarkedAsUnread)
{
    LOG("Toggle chat is marked as unread" << chatId << isMarkedAsUnread);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "toggleChatIsMarkedAsUnread");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("is_marked_as_unread", isMarkedAsUnread);
    this->sendRequest(requestObject);
}

void TDLibWrapper::toggleChatIsPinned(qlonglong chatId, bool isPinned)
{
    LOG("Toggle chat is pinned" << chatId << isPinned);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "toggleChatIsPinned");
    QVariantMap chatListMap;
    chatListMap.insert(_TYPE, CHAT_LIST_MAIN);
    requestObject.insert("chat_list", chatListMap);
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("is_pinned", isPinned);
    requestObject.insert("is_marked_as_unread", isPinned);
    this->sendRequest(requestObject);
}

void TDLibWrapper::setChatDraftMessage(qlonglong chatId, qlonglong threadId, qlonglong replyToMessageId, const QString &draft)
{
    LOG("Set Draft Message" << chatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setChatDraftMessage");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(THREAD_ID, threadId);

    // Bozza vuota = azzeramento: TDLib cancella la bozza SOLO se draft_message è
    // assente (null). Mandare un draftMessage con testo vuoto lascia una bozza
    // "fantasma" (spesso con reply_to) che continua a comparire nella lista chat
    // e a ricomparire nel composer dopo l'invio.
    if (draft.isEmpty()) {
        this->sendRequest(requestObject);
        return;
    }

    QVariantMap draftMessage;
    QVariantMap draftContent;
    QVariantMap formattedText;

    formattedText.insert("text", draft);
    formattedText.insert(_TYPE, "formattedText");
    // TDLib 1.8.67: il testo della bozza sta in `content` (draftMessageContentText),
    // non piu' in `input_message_text`.
    draftContent.insert(_TYPE, "draftMessageContentText");
    draftContent.insert("text", formattedText);
    draftMessage.insert(_TYPE, "draftMessage");
    draftMessage.insert("content", draftContent);

    if (versionNumber > VERSION_NUMBER(1,8,20)) {
        QVariantMap replyTo;
        replyTo.insert(_TYPE, TYPE_INPUT_MESSAGE_REPLY_TO_MESSAGE);
        replyTo.insert(CHAT_ID, chatId);
        replyTo.insert(MESSAGE_ID, replyToMessageId);
        draftMessage.insert(REPLY_TO, replyTo);
    } else {
        draftMessage.insert(REPLY_TO_MESSAGE_ID, replyToMessageId);
    }

    requestObject.insert("draft_message", draftMessage);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getInlineQueryResults(qlonglong botUserId, qlonglong chatId, const QVariantMap &userLocation, const QString &query, const QString &offset, const QString &extra)
{

    LOG("Get Inline Query Results" << chatId << query);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getInlineQueryResults");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("bot_user_id", botUserId);
    if(!userLocation.isEmpty()) {
        requestObject.insert("user_location", userLocation);
    }
    requestObject.insert("query", query);
    requestObject.insert("offset", offset);
    requestObject.insert(_EXTRA, extra);

    this->sendRequest(requestObject);
}

void TDLibWrapper::sendInlineQueryResultMessage(qlonglong chatId, qlonglong threadId, qlonglong replyToMessageId, const QString &queryId, const QString &resultId)
{

    LOG("Send Inline Query Result Message" << chatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "sendInlineQueryResultMessage");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("message_thread_id", threadId);
    requestObject.insert("reply_to_message_id", replyToMessageId);
    requestObject.insert("query_id", queryId);
    requestObject.insert("result_id", resultId);

    this->sendRequest(requestObject);
}

void TDLibWrapper::sendBotStartMessage(qlonglong botUserId, qlonglong chatId, const QString &parameter, const QString &extra)
{

    LOG("Send Bot Start Message" << botUserId << chatId << parameter << extra);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "sendBotStartMessage");
    requestObject.insert("bot_user_id", botUserId);
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("parameter", parameter);
    requestObject.insert(_EXTRA, extra);

    this->sendRequest(requestObject);
}

void TDLibWrapper::cancelDownloadFile(int fileId)
{
    LOG("Cancel Download File" << fileId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "cancelDownloadFile");
    requestObject.insert("file_id", fileId);
    requestObject.insert("only_if_pending", false);

    this->sendRequest(requestObject);
}

void TDLibWrapper::cancelUploadFile(int fileId)
{
    LOG("Cancel Upload File" << fileId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "cancelUploadFile");
    requestObject.insert("file_id", fileId);

    this->sendRequest(requestObject);
}

void TDLibWrapper::deleteFile(int fileId)
{
    LOG("Delete cached File" << fileId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "deleteFile");
    requestObject.insert("file_id", fileId);

    this->sendRequest(requestObject);
}

void TDLibWrapper::setName(const QString &firstName, const QString &lastName)
{
    LOG("Set name of current user" << firstName << lastName);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setName");
    requestObject.insert("first_name", firstName);
    requestObject.insert("last_name", lastName);

    this->sendRequest(requestObject);
}

void TDLibWrapper::setUsername(const QString &userName)
{
    LOG("Set username of current user" << userName);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setUsername");
    requestObject.insert("username", userName);

    this->sendRequest(requestObject);
}

void TDLibWrapper::setUserPrivacySettingRule(TDLibWrapper::UserPrivacySetting setting, TDLibWrapper::UserPrivacySettingRule rule)
{
    LOG("Set user privacy setting rule of current user" << setting << rule);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setUserPrivacySettingRules");

    QVariantMap settingMap;
    switch (setting) {
    case SettingShowStatus:
        settingMap.insert(_TYPE, "userPrivacySettingShowStatus");
        break;
    case SettingShowPhoneNumber:
        settingMap.insert(_TYPE, "userPrivacySettingShowPhoneNumber");
        break;
    case SettingAllowChatInvites:
        settingMap.insert(_TYPE, "userPrivacySettingAllowChatInvites");
        break;
    case SettingShowProfilePhoto:
        settingMap.insert(_TYPE, "userPrivacySettingShowProfilePhoto");
        break;
    case SettingAllowFindingByPhoneNumber:
        settingMap.insert(_TYPE, "userPrivacySettingAllowFindingByPhoneNumber");
        break;
    case SettingShowLinkInForwardedMessages:
        settingMap.insert(_TYPE, "userPrivacySettingShowLinkInForwardedMessages");
        break;
    case SettingAllowCalls:
        settingMap.insert(_TYPE, "userPrivacySettingAllowCalls");
        break;
    case SettingAllowPrivateVoiceAndVideoNoteMessages:
        settingMap.insert(_TYPE, "userPrivacySettingAllowPrivateVoiceAndVideoNoteMessages");
        break;
    case SettingUnknown:
        return;
    }
    requestObject.insert("setting", settingMap);


    QVariantMap ruleMap;
    switch (rule) {
    case RuleAllowAll:
        ruleMap.insert(_TYPE, "userPrivacySettingRuleAllowAll");
        break;
    case RuleAllowContacts:
        ruleMap.insert(_TYPE, "userPrivacySettingRuleAllowContacts");
        break;
    case RuleRestrictAll:
        ruleMap.insert(_TYPE, "userPrivacySettingRuleRestrictAll");
        break;
    }
    QVariantList ruleMaps;
    ruleMaps.append(ruleMap);
    QVariantMap encapsulatedRules;
    encapsulatedRules.insert(_TYPE, "userPrivacySettingRules");
    encapsulatedRules.insert("rules", ruleMaps);
    requestObject.insert("rules", encapsulatedRules);

    this->sendRequest(requestObject);
}

void TDLibWrapper::setUserPrivacySettingAllowedUsers(TDLibWrapper::UserPrivacySetting setting, const QVariantList &userIds, bool allowOnly)
{
    // allowOnly=true: "Solo i selezionati" (consenti SOLO questi, vieta il resto).
    // allowOnly=false: "Tutti tranne" (vieta questi, consenti il resto).
    LOG("Set privacy selected users" << setting << userIds.size() << "allowOnly" << allowOnly);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setUserPrivacySettingRules");

    QVariantMap settingMap;
    if (setting == SettingAllowPrivateVoiceAndVideoNoteMessages) {
        settingMap.insert(_TYPE, "userPrivacySettingAllowPrivateVoiceAndVideoNoteMessages");
    } else if (setting == SettingAllowCalls) {
        settingMap.insert(_TYPE, "userPrivacySettingAllowCalls");
    } else {
        return; // non supportato per gli altri setting
    }
    requestObject.insert("setting", settingMap);

    QVariantList ids;
    for (const QVariant &v : userIds) {
        ids.append(v.toLongLong());
    }
    QVariantMap usersRule;
    usersRule.insert(_TYPE, allowOnly ? "userPrivacySettingRuleAllowUsers" : "userPrivacySettingRuleRestrictUsers");
    usersRule.insert("user_ids", ids);
    QVariantMap fallbackRule;
    fallbackRule.insert(_TYPE, allowOnly ? "userPrivacySettingRuleRestrictAll" : "userPrivacySettingRuleAllowAll");
    QVariantList ruleMaps;
    // Le eccezioni (allow/restrict utenti) vanno PRIMA della regola generale.
    ruleMaps.append(usersRule);
    ruleMaps.append(fallbackRule);
    QVariantMap encapsulatedRules;
    encapsulatedRules.insert(_TYPE, "userPrivacySettingRules");
    encapsulatedRules.insert("rules", ruleMaps);
    requestObject.insert("rules", encapsulatedRules);

    this->sendRequest(requestObject);
}

void TDLibWrapper::getUserPrivacySettingRules(TDLibWrapper::UserPrivacySetting setting)
{
    LOG("Getting user privacy setting rules of current user" << setting);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getUserPrivacySettingRules");
    requestObject.insert(_EXTRA, setting);

    QVariantMap settingMap;
    switch (setting) {
    case SettingShowStatus:
        settingMap.insert(_TYPE, "userPrivacySettingShowStatus");
        break;
    case SettingShowPhoneNumber:
        settingMap.insert(_TYPE, "userPrivacySettingShowPhoneNumber");
        break;
    case SettingAllowChatInvites:
        settingMap.insert(_TYPE, "userPrivacySettingAllowChatInvites");
        break;
    case SettingShowProfilePhoto:
        settingMap.insert(_TYPE, "userPrivacySettingShowProfilePhoto");
        break;
    case SettingAllowFindingByPhoneNumber:
        settingMap.insert(_TYPE, "userPrivacySettingAllowFindingByPhoneNumber");
        break;
    case SettingShowLinkInForwardedMessages:
        settingMap.insert(_TYPE, "userPrivacySettingShowLinkInForwardedMessages");
        break;
    case SettingAllowCalls:
        settingMap.insert(_TYPE, "userPrivacySettingAllowCalls");
        break;
    case SettingAllowPrivateVoiceAndVideoNoteMessages:
        settingMap.insert(_TYPE, "userPrivacySettingAllowPrivateVoiceAndVideoNoteMessages");
        break;
    case SettingUnknown:
        return;
    }
    requestObject.insert("setting", settingMap);

    this->sendRequest(requestObject);
}

void TDLibWrapper::setProfilePhoto(const QString &filePath)
{
    LOG("Set a profile photo" << filePath);

    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setProfilePhoto");
    requestObject.insert(_EXTRA, "setProfilePhoto");
    QVariantMap inputChatPhoto;
    inputChatPhoto.insert(_TYPE, "inputChatPhotoStatic");
    QVariantMap inputFile;
    inputFile.insert(_TYPE, "inputFileLocal");
    inputFile.insert("path", filePath);
    inputChatPhoto.insert("photo", inputFile);
    requestObject.insert("photo", inputChatPhoto);

    this->sendRequest(requestObject);
}

void TDLibWrapper::deleteProfilePhoto(const QString &profilePhotoId)
{
    LOG("Delete a profile photo" << profilePhotoId);

    QVariantMap requestObject;
    requestObject.insert(_TYPE, "deleteProfilePhoto");
    requestObject.insert(_EXTRA, "deleteProfilePhoto");
    requestObject.insert("profile_photo_id", profilePhotoId);

    this->sendRequest(requestObject);
}

void TDLibWrapper::changeStickerSet(const QString &stickerSetId, bool isInstalled, const QString &stickerType)
{
    LOG("Change sticker set" << stickerSetId << isInstalled << stickerType);

    QVariantMap requestObject;
    requestObject.insert(_TYPE, "changeStickerSet");
    // L'@extra include il tipo (Regular/CustomEmoji) per indirizzare il
    // refresh QML alla lista giusta dopo la rimozione/installazione.
    const QString typeToken = stickerType == QLatin1String("stickerTypeCustomEmoji")
        ? QStringLiteral("CustomEmoji") : QStringLiteral("Regular");
    const QString action = isInstalled ? QStringLiteral("installStickerSet") : QStringLiteral("removeStickerSet");
    requestObject.insert(_EXTRA, QString("%1:%2:%3").arg(action).arg(typeToken).arg(stickerSetId));
    requestObject.insert("set_id", stickerSetId);
    requestObject.insert("is_installed", isInstalled);

    this->sendRequest(requestObject);
}

void TDLibWrapper::reorderInstalledStickerSets(const QString &stickerType, const QVariantList &stickerSetIds)
{
    LOG("Reorder installed sticker sets" << stickerType << stickerSetIds.size());

    QVariantMap requestObject;
    requestObject.insert(_TYPE, "reorderInstalledStickerSets");
    QVariantMap typeObject;
    typeObject.insert(_TYPE, stickerType);
    requestObject.insert("sticker_type", typeObject);
    requestObject.insert("sticker_set_ids", stickerSetIds);

    this->sendRequest(requestObject);
}

void TDLibWrapper::getActiveSessions()
{
    LOG("Get active sessions");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getActiveSessions");
    this->sendRequest(requestObject);
}

void TDLibWrapper::terminateSession(const QString &sessionId)
{
    LOG("Terminate session" << sessionId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "terminateSession");
    requestObject.insert(_EXTRA, "terminateSession");
    requestObject.insert("session_id", sessionId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getMessageAvailableReactions(qlonglong chatId, qlonglong messageId)
{
    LOG("Get available reactions for message" << chatId << messageId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getMessageAvailableReactions");
    requestObject.insert(_EXTRA, QString::number(messageId));
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getMessageAddedReactions(qlonglong chatId, qlonglong messageId)
{
    LOG("Get added reactions for message" << chatId << messageId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getMessageAddedReactions");
    requestObject.insert(_EXTRA, QString::number(messageId));
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    // reaction_type omesso = tutte le reaction; offset vuoto = dall'inizio.
    requestObject.insert("offset", QString());
    requestObject.insert("limit", 50);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getMessageViewers(qlonglong chatId, qlonglong messageId)
{
    LOG("Get message viewers" << chatId << messageId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getMessageViewers");
    requestObject.insert(_EXTRA, QStringLiteral("viewers:") + QString::number(messageId));
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getMessageThread(qlonglong chatId, qlonglong messageId)
{
    LOG("Get message thread" << chatId << messageId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getMessageThread");
    requestObject.insert(_EXTRA, QString("getMessageThread:%1:%2").arg(chatId).arg(messageId));
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getPageSource(const QString &address)
{
    QUrl url = QUrl(address);
    QNetworkRequest request(url);
    request.setAttribute(QNetworkRequest::FollowRedirectsAttribute, true);
    request.setHeader(QNetworkRequest::UserAgentHeader, "RooTelegram Bot (Sailfish OS)");
    request.setRawHeader(QByteArray("Accept"), QByteArray("text/html,application/xhtml+xml"));
    request.setRawHeader(QByteArray("Accept-Charset"), QByteArray("utf-8"));
    request.setRawHeader(QByteArray("Connection"), QByteArray("close"));
    request.setRawHeader(QByteArray("Cache-Control"), QByteArray("max-age=0"));
    QNetworkReply *reply = manager->get(request);

    connect(reply, SIGNAL(finished()), this, SLOT(handleGetPageSourceFinished()));
}

void TDLibWrapper::addMessageReaction(qlonglong chatId, qlonglong messageId, const QString &reaction)
{
    QVariantMap requestObject;
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    requestObject.insert("is_big", false);
    if (versionNumber > VERSION_NUMBER(1,8,5)) {
        // "reaction_type": {
        //     "@type": "reactionTypeEmoji",
        //     "emoji": "..."
        // }
        QVariantMap reactionType;
        reactionType.insert(_TYPE, REACTION_TYPE_EMOJI);
        reactionType.insert(EMOJI, reaction);
        requestObject.insert(REACTION_TYPE, reactionType);
        requestObject.insert(_TYPE, "addMessageReaction");
        LOG("Add message reaction" << chatId << messageId << reaction);
    } else {
        requestObject.insert("reaction", reaction);
        requestObject.insert(_TYPE, "setMessageReaction");
        LOG("Toggle message reaction" << chatId << messageId << reaction);
    }
    this->sendRequest(requestObject);
}

void TDLibWrapper::removeMessageReaction(qlonglong chatId, qlonglong messageId, const QString &reaction)
{
    QVariantMap requestObject;
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    if (versionNumber > VERSION_NUMBER(1,8,5)) {
        // "reaction_type": {
        //     "@type": "reactionTypeEmoji",
        //     "emoji": "..."
        // }
        QVariantMap reactionType;
        reactionType.insert(_TYPE, REACTION_TYPE_EMOJI);
        reactionType.insert(EMOJI, reaction);
        requestObject.insert(REACTION_TYPE, reactionType);
        requestObject.insert(_TYPE, "removeMessageReaction");
        LOG("Remove message reaction" << chatId << messageId << reaction);
    } else {
        requestObject.insert("reaction", reaction);
        requestObject.insert(_TYPE, "setMessageReaction");
        LOG("Toggle message reaction" << chatId << messageId << reaction);
    }
    this->sendRequest(requestObject);
}

void TDLibWrapper::setCustomEmojiReaction(qlonglong chatId, qlonglong messageId, const QString &customEmojiId, bool add)
{
    LOG("Custom emoji reaction" << chatId << messageId << customEmojiId << add);
    QVariantMap reactionType;
    reactionType.insert(_TYPE, "reactionTypeCustomEmoji");
    reactionType.insert("custom_emoji_id", customEmojiId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, add ? "addMessageReaction" : "removeMessageReaction");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    requestObject.insert(REACTION_TYPE, reactionType);
    if (add) {
        requestObject.insert("is_big", false);
    }
    this->sendRequest(requestObject);
}

void TDLibWrapper::setNetworkType(NetworkType networkType)
{
    LOG("Set network type" << networkType);

    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setNetworkType");
    requestObject.insert(_EXTRA, "setNetworkType");
    QVariantMap networkTypeObject;
    switch (networkType) {
    case Mobile:
        networkTypeObject.insert(_TYPE, "networkTypeMobile");
        break;
    case MobileRoaming:
        networkTypeObject.insert(_TYPE, "networkTypeMobileRoaming");
        break;
    case None:
        networkTypeObject.insert(_TYPE, "networkTypeNone");
        break;
    case Other:
        networkTypeObject.insert(_TYPE, "networkTypeOther");
        break;
    case WiFi:
        networkTypeObject.insert(_TYPE, "networkTypeWiFi");
        break;
    default:
        networkTypeObject.insert(_TYPE, "networkTypeOther");
        break;
    }

    requestObject.insert(TYPE, networkTypeObject);

    this->sendRequest(requestObject);
}

void TDLibWrapper::setInactiveSessionTtl(int days)
{
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setInactiveSessionTtl");
    requestObject.insert("inactive_session_ttl_days", days);
    this->sendRequest(requestObject);
}

// ── Proxy (anti-censura) ────────────────────────────────────────────────────
void TDLibWrapper::getProxies()
{
    LOG("Retrieving proxy list");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getProxies");
    requestObject.insert(_EXTRA, "getProxies");
    this->sendRequest(requestObject);
}

void TDLibWrapper::addProxyMtproto(const QString &server, int port, const QString &secret, bool enable)
{
    LOG("Adding MTProto proxy" << server << port);
    QVariantMap type;
    type.insert(_TYPE, "proxyTypeMtproto");
    type.insert("secret", secret);
    QVariantMap proxy;
    proxy.insert(_TYPE, "proxy");
    proxy.insert("server", server);
    proxy.insert("port", port);
    proxy.insert(TYPE, type);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "addProxy");
    requestObject.insert("proxy", proxy);
    requestObject.insert("enable", enable);
    requestObject.insert("comment", QString());
    this->sendRequest(requestObject);
    this->getProxies();   // ricarica la lista con il nuovo proxy
}

void TDLibWrapper::addProxySocks5(const QString &server, int port, const QString &username, const QString &password, bool enable)
{
    LOG("Adding SOCKS5 proxy" << server << port);
    QVariantMap type;
    type.insert(_TYPE, "proxyTypeSocks5");
    type.insert("username", username);
    type.insert("password", password);
    QVariantMap proxy;
    proxy.insert(_TYPE, "proxy");
    proxy.insert("server", server);
    proxy.insert("port", port);
    proxy.insert(TYPE, type);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "addProxy");
    requestObject.insert("proxy", proxy);
    requestObject.insert("enable", enable);
    requestObject.insert("comment", QString());
    this->sendRequest(requestObject);
    this->getProxies();   // ricarica la lista con il nuovo proxy
}

void TDLibWrapper::addProxyHttp(const QString &server, int port, const QString &username, const QString &password, bool httpOnly, bool enable)
{
    LOG("Adding HTTP proxy" << server << port);
    QVariantMap type;
    type.insert(_TYPE, "proxyTypeHttp");
    type.insert("username", username);
    type.insert("password", password);
    type.insert("http_only", httpOnly);
    QVariantMap proxy;
    proxy.insert(_TYPE, "proxy");
    proxy.insert("server", server);
    proxy.insert("port", port);
    proxy.insert(TYPE, type);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "addProxy");
    requestObject.insert("proxy", proxy);
    requestObject.insert("enable", enable);
    requestObject.insert("comment", QString());
    this->sendRequest(requestObject);
    this->getProxies();   // ricarica la lista con il nuovo proxy
}

void TDLibWrapper::enableProxy(int proxyId)
{
    LOG("Enabling proxy" << proxyId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "enableProxy");
    requestObject.insert("proxy_id", proxyId);
    this->sendRequest(requestObject);
    this->getProxies();   // ricarica la lista (is_enabled aggiornato)
}

void TDLibWrapper::disableProxy()
{
    LOG("Disabling proxy (direct connection)");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "disableProxy");
    this->sendRequest(requestObject);
    this->getProxies();
}

void TDLibWrapper::removeProxy(int proxyId)
{
    LOG("Removing proxy" << proxyId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "removeProxy");
    requestObject.insert("proxy_id", proxyId);
    this->sendRequest(requestObject);
    this->getProxies();
}

void TDLibWrapper::pingProxy(int proxyId)
{
    LOG("Pinging proxy" << proxyId);
    // La nuova API pingProxy vuole l'oggetto proxy completo, non più il proxy_id:
    // lo recuperiamo dalla cache (ogni addedProxy contiene il suo oggetto "proxy").
    QVariantMap proxy;
    for (const QVariant &p : this->proxies) {
        const QVariantMap added = p.toMap();
        if (added.value("id").toInt() == proxyId) {
            proxy = added.value("proxy").toMap();
            break;
        }
    }
    if (proxy.isEmpty()) {
        LOG("pingProxy: proxy id not found in cache" << proxyId);
        return;
    }
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "pingProxy");
    requestObject.insert(_EXTRA, QStringLiteral("pingProxy:") + QString::number(proxyId));
    requestObject.insert("proxy", proxy);
    this->sendRequest(requestObject);
}

QVariantList TDLibWrapper::getCachedProxies() const
{
    return this->proxies;
}

QVariantMap TDLibWrapper::enabledSocks5Proxy() const
{
    for (const QVariant &p : this->proxies) {
        const QVariantMap added = p.toMap();
        // addedProxy = { id, is_enabled, comment, proxy:{ server, port, type } }
        const QVariantMap proxy = added.value("proxy").toMap();
        if (added.value("is_enabled").toBool()
                && proxy.value(TYPE).toMap().value(_TYPE).toString() == QStringLiteral("proxyTypeSocks5")) {
            return proxy;   // oggetto interno: il CallManager legge server/port/type
        }
    }
    return QVariantMap();
}

void TDLibWrapper::handleProxiesReceived(const QVariantList &proxies)
{
    this->proxies = proxies;
    emit proxiesReceived(proxies);
}

void TDLibWrapper::handleProxyPinged(const QString &extra, double seconds)
{
    const int proxyId = extra.section(':', 1, 1).toInt();
    emit proxyPinged(proxyId, seconds);
}

void TDLibWrapper::searchEmoji(const QString &queryString)
{
    LOG("Searching emoji" << queryString);
    while (this->emojiSearchWorker.isRunning()) {
        this->emojiSearchWorker.requestInterruption();
    }
    this->emojiSearchWorker.setParameters(queryString);
    this->emojiSearchWorker.start();
}

QVariantMap TDLibWrapper::getUserInformation()
{
    return this->userInformation;
}

QVariantMap TDLibWrapper::getUserInformation(const QString &userId)
{
    // LOG("Returning user information for ID" << userId);
    return this->usersById.value(userId).toMap();
}

bool TDLibWrapper::hasUserInformation(const QString &userId)
{
    return this->usersById.contains(userId);
}

QVariantMap TDLibWrapper::getUserInformationByName(const QString &userName)
{
    return this->usersByName.value(userName).toMap();
}

TDLibWrapper::UserPrivacySettingRule TDLibWrapper::getUserPrivacySettingRule(TDLibWrapper::UserPrivacySetting userPrivacySetting)
{
    return this->userPrivacySettingRules.value(userPrivacySetting, UserPrivacySettingRule::RuleAllowAll);
}

QVariantList TDLibWrapper::getUserPrivacySettingAllowedUserIds(TDLibWrapper::UserPrivacySetting userPrivacySetting)
{
    return this->userPrivacySettingAllowedUserIds.value(userPrivacySetting, QVariantList());
}

QVariantList TDLibWrapper::getUserPrivacySettingRestrictedUserIds(TDLibWrapper::UserPrivacySetting userPrivacySetting)
{
    return this->userPrivacySettingRestrictedUserIds.value(userPrivacySetting, QVariantList());
}

QVariantMap TDLibWrapper::getUnreadMessageInformation()
{
    return this->unreadMessageInformation;
}

QVariantMap TDLibWrapper::getUnreadChatInformation()
{
    return this->unreadChatInformation;
}

QVariantMap TDLibWrapper::getBasicGroup(qlonglong groupId) const
{
    const Group* group = basicGroups.value(groupId);
    if (group) {
        LOG("Returning basic group information for ID" << groupId);
        return group->groupInfo;
    } else {
        LOG("No super group information for ID" << groupId);
        return QVariantMap();
    }
}

QVariantMap TDLibWrapper::getSuperGroup(qlonglong groupId) const
{
    const Group* group = superGroups.value(groupId);
    if (group) {
        LOG("Returning super group information for ID" << groupId);
        return group->groupInfo;
    } else {
        LOG("No super group information for ID" << groupId);
        return QVariantMap();
    }
}

QVariantMap TDLibWrapper::getChat(const QString &chatId)
{
    LOG("Returning chat information for ID" << chatId);
    return this->chats.value(chatId).toMap();
}

QVariantMap TDLibWrapper::getDefaultBackground(bool forDarkTheme)
{
    return forDarkTheme ? this->defaultBackgroundDark : this->defaultBackgroundLight;
}

void TDLibWrapper::handleDefaultBackgroundUpdated(bool forDarkTheme, const QVariantMap &background)
{
    if (forDarkTheme) {
        this->defaultBackgroundDark = background;
    } else {
        this->defaultBackgroundLight = background;
    }
    emit defaultBackgroundUpdated(forDarkTheme, background);
}

// Tiene aggiornato il campo «background» della chat salvata, cosi' chi apre la
// chat dopo l'aggiornamento lo trova gia' in getChat().
void TDLibWrapper::handleChatBackgroundUpdated(qlonglong chatId, const QVariantMap &chatBackground)
{
    const QString chatIdString = QString::number(chatId);
    QVariantMap chatInformation = this->chats.value(chatIdString).toMap();
    if (!chatInformation.isEmpty()) {
        if (chatBackground.isEmpty()) {
            chatInformation.remove("background");
        } else {
            chatInformation.insert("background", chatBackground);
        }
        this->chats.insert(chatIdString, chatInformation);
    }
    emit chatBackgroundUpdated(chatId, chatBackground);
}

QStringList TDLibWrapper::getChatReactions(const QString &chatId)
{
    LOG("Obtaining chat reactions for chat" << chatId);
    const QVariant available_reactions(chats.value(chatId).toMap().value(CHAT_AVAILABLE_REACTIONS));
    const QVariantMap map(available_reactions.toMap());
    const QString reactions_type(map.value(_TYPE).toString());
    if (reactions_type == CHAT_AVAILABLE_REACTIONS_ALL) {
        LOG("Chat uses all available reactions, currently available number" << activeEmojiReactions.size());
        return activeEmojiReactions;
    } else if (reactions_type == CHAT_AVAILABLE_REACTIONS_SOME) {
        LOG("Chat uses reduced set of reactions");
        const QVariantList reactions(map.value(REACTIONS).toList());
        const int n = reactions.count();
        QStringList emojis;

        // "available_reactions": {
        //     "@type": "chatAvailableReactionsSome",
        //     "reactions": [
        //         {
        //             "@type": "reactionTypeEmoji",
        //             "emoji": "..."
        //         },
        emojis.reserve(n);
        for (int i = 0; i < n; i++) {
            const QVariantMap reaction(reactions.at(i).toMap());
            if (reaction.value(_TYPE).toString() == REACTION_TYPE_EMOJI) {
                const QString emoji(reaction.value(EMOJI).toString());
                if (!emoji.isEmpty()) {
                    emojis.append(emoji);
                }
            }
        }
        LOG("Found emojis for this chat" << emojis.size());
        return emojis;
    } else if (reactions_type.isEmpty()) {
        LOG("No chat reaction type specified, using all reactions");
        return available_reactions.toStringList();
    } else {
        LOG("Unknown chat reaction type" << reactions_type);
        return QStringList();
    }
}

QVariantMap TDLibWrapper::getSecretChatFromCache(qlonglong secretChatId)
{
    return this->secretChats.value(secretChatId);
}

QString TDLibWrapper::getOptionString(const QString &optionName)
{
    return this->options.value(optionName).toString();
}

namespace {

// I file che salviamo per l'utente (Download, Immagini) devono essere leggibili
// anche da FUORI la nostra sandbox, in particolare dalle app Android: girano in
// un container con gli uid mappati (l'uid host 500000 e' root del container),
// quindi per loro siamo "altri" e senza il bit di lettura per altri vedono un
// file che non possono aprire — "formato non supportato", anteprima vuota —
// nonostante il contenuto sia integro. (Sul PC via KDE Connect funziona perche'
// quel trasferimento gira come defaultuser, cioe' il proprietario del file.)
// QFile::copy non garantisce i permessi del file creato: li fissiamo a 0644.
void makeFileReadableOutsideSandbox(const QString &filePath)
{
    QFile::setPermissions(filePath, QFileDevice::ReadOwner | QFileDevice::WriteOwner
                                    | QFileDevice::ReadGroup | QFileDevice::ReadOther);
}

// Distingue "lo stesso allegato salvato di nuovo" (→ riusiamo la copia che c'e'
// gia') da "due file diversi che si chiamano uguale" (→ va de-duplicato il
// nome). Dimensione diversa = file diverso, senza leggere niente. A parita' di
// dimensione confrontiamo il contenuto solo sotto la soglia: sui video grossi
// una seconda lettura integrale bloccherebbe il thread della UI, e nome +
// dimensione identici su contenuti diversi e' un caso che in pratica non capita.
bool isSameFileContent(const QString &firstPath, const QString &secondPath)
{
    const qint64 fullCompareLimitBytes = 8LL * 1024 * 1024;
    QFileInfo firstInfo(firstPath);
    QFileInfo secondInfo(secondPath);
    if (firstInfo.size() != secondInfo.size()) {
        return false;
    }
    if (firstInfo.size() == 0 || firstInfo.size() > fullCompareLimitBytes) {
        return true;
    }
    QFile firstFile(firstPath);
    QFile secondFile(secondPath);
    if (!firstFile.open(QIODevice::ReadOnly) || !secondFile.open(QIODevice::ReadOnly)) {
        // Non riusciamo a leggere: meglio de-duplicare che sovrascrivere o
        // riaprire il file sbagliato.
        return false;
    }
    while (!firstFile.atEnd()) {
        if (firstFile.read(65536) != secondFile.read(65536)) {
            return false;
        }
    }
    return true;
}

// "File.pdf" occupato → "File (1).pdf", "File (2).pdf", ... Stringa vuota se
// non troviamo un nome libero (situazione assurda, ma non vogliamo un ciclo
// infinito ne' sovrascrivere).
QString deduplicatedFilePath(const QString &destinationDir, const QString &fileName)
{
    const QFileInfo nameInfo(fileName);
    const QString baseName = nameInfo.completeBaseName();
    const QString suffix = nameInfo.suffix();
    const QString dottedSuffix = suffix.isEmpty() ? QString() : QStringLiteral(".") + suffix;
    for (int counter = 1; counter < 1000; ++counter) {
        const QString candidate = destinationDir + "/" + baseName
                                  + QStringLiteral(" (%1)").arg(counter) + dottedSuffix;
        if (!QFile::exists(candidate)) {
            return candidate;
        }
    }
    return QString();
}

}

void TDLibWrapper::copyFileToDownloads(const QString &filePath, bool openAfterCopy, const QString &subDir)
{
    LOG("Copy file to downloads" << filePath << openAfterCopy << subDir);
    QFileInfo fileInfo(filePath);
    if (!fileInfo.exists()) {
        emit copyToDownloadsError(fileInfo.fileName(), filePath);
        return;
    }
    QString destinationDir = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
    if (destinationDir.isEmpty()) {
        destinationDir = QDir::homePath() + "/Downloads";
    }
    if (!subDir.isEmpty()) {
        destinationDir += "/" + subDir;
    }
    QDir().mkpath(destinationDir);
    QString downloadFilePath = destinationDir + "/" + fileInfo.fileName();
    // Collisione di nome: due allegati DIVERSI che si chiamano entrambi
    // "File.pdf" finivano sullo stesso path, e il ramo "esiste gia'" saltava la
    // copia riaprendo il PRIMO file — il secondo download sembrava riuscito ma
    // mostrava il vecchio contenuto. Ora il nome viene de-duplicato; se invece
    // e' davvero lo stesso file, riusiamo la copia esistente come prima.
    if (QFile::exists(downloadFilePath) && !isSameFileContent(filePath, downloadFilePath)) {
        downloadFilePath = deduplicatedFilePath(destinationDir, fileInfo.fileName());
        if (downloadFilePath.isEmpty()) {
            emit copyToDownloadsError(fileInfo.fileName(), destinationDir);
            return;
        }
    }
    if (!QFile::exists(downloadFilePath) && !QFile::copy(filePath, downloadFilePath)) {
        emit copyToDownloadsError(QFileInfo(downloadFilePath).fileName(), downloadFilePath);
        return;
    }
    makeFileReadableOutsideSandbox(downloadFilePath);
    if (openAfterCopy) {
        this->openFileOnDevice(downloadFilePath);
    } else {
        emit copyToDownloadsSuccessful(QFileInfo(downloadFilePath).fileName(), downloadFilePath);
    }
}

void TDLibWrapper::copyFileToPictures(const QString &filePath, const QString &subDir)
{
    LOG("Copy file to pictures" << filePath << subDir);
    QFileInfo fileInfo(filePath);
    if (!fileInfo.exists()) {
        emit copyToDownloadsError(fileInfo.fileName(), filePath);
        return;
    }
    QString destinationDir = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
    if (destinationDir.isEmpty()) {
        destinationDir = QDir::homePath() + "/Pictures";
    }
    if (!subDir.isEmpty()) {
        destinationDir += "/" + subDir;
    }
    QDir().mkpath(destinationDir);
    QString destinationPath = destinationDir + "/" + fileInfo.fileName();
    if (QFile::exists(destinationPath) && !isSameFileContent(filePath, destinationPath)) {
        destinationPath = deduplicatedFilePath(destinationDir, fileInfo.fileName());
        if (destinationPath.isEmpty()) {
            emit copyToDownloadsError(fileInfo.fileName(), destinationDir);
            return;
        }
    }
    if (!QFile::exists(destinationPath) && !QFile::copy(filePath, destinationPath)) {
        emit copyToDownloadsError(QFileInfo(destinationPath).fileName(), destinationPath);
        return;
    }
    makeFileReadableOutsideSandbox(destinationPath);
    emit copyToDownloadsSuccessful(QFileInfo(destinationPath).fileName(), destinationPath);
}

void TDLibWrapper::openFileOnDevice(const QString &filePath)
{
    LOG("Open file on device:" << filePath);
    emit openFileExternally(filePath);
}

void TDLibWrapper::controlScreenSaver(bool enabled)
{
    if (enabled) {
        mceInterface->displayCancelBlankingPause();
    } else {
        mceInterface->displayBlankingPause();
    }
}

bool TDLibWrapper::getJoinChatRequested()
{
    return this->joinChatRequested;
}

void TDLibWrapper::registerJoinChat()
{
    this->joinChatRequested = false;
}

DBusAdaptor *TDLibWrapper::getDBusAdaptor()
{
    return this->dbusInterface->getDBusAdaptor();
}

void TDLibWrapper::handleVersionDetected(const QString &version)
{
    this->versionString = version;
    const QStringList parts(version.split('.'));
    uint major, minor, release;
    bool ok;
    if (parts.count() >= 3 &&
       (major = parts.at(0).toInt(&ok), ok) &&
       (minor = parts.at(1).toInt(&ok), ok) &&
       (release = parts.at(2).toInt(&ok), ok)) {
        versionNumber = VERSION_NUMBER(major, minor, release);
    }
    emit versionDetected(version);
}

void TDLibWrapper::handleAuthorizationStateChanged(const QString &authorizationState, const QVariantMap authorizationStateData)
{
    if (authorizationState == "authorizationStateClosed") {
        this->authorizationState = AuthorizationState::Closed;
    }

    if (authorizationState == "authorizationStateClosing") {
        this->authorizationState = AuthorizationState::Closing;
    }

    if (authorizationState == "authorizationStateLoggingOut") {
        this->authorizationState = AuthorizationState::LoggingOut;
    }

    if (authorizationState == "authorizationStateReady") {
        this->authorizationState = AuthorizationState::AuthorizationReady;
    }

    if (authorizationState == "authorizationStateWaitCode") {
        this->authorizationState = AuthorizationState::WaitCode;
    }

    if (authorizationState == "authorizationStateWaitEncryptionKey") {
        this->setEncryptionKey();
        this->authorizationState = AuthorizationState::WaitEncryptionKey;
    }

    if (authorizationState == "authorizationStateWaitOtherDeviceConfirmation") {
        this->authorizationState = AuthorizationState::WaitOtherDeviceConfirmation;
    }

    if (authorizationState == "authorizationStateWaitPassword") {
        this->authorizationState = AuthorizationState::WaitPassword;
    }

    if (authorizationState == "authorizationStateWaitPhoneNumber") {
        this->authorizationState = AuthorizationState::WaitPhoneNumber;
    }

    if (authorizationState == "authorizationStateWaitRegistration") {
        this->authorizationState = AuthorizationState::WaitRegistration;
    }

    if (authorizationState == "authorizationStateWaitTdlibParameters") {
        this->setInitialParameters();
        this->authorizationState = AuthorizationState::WaitTdlibParameters;
    }
    if (authorizationState == "authorizationStateLoggingOut") {
        this->authorizationState = AuthorizationState::AuthorizationStateLoggingOut;
    }
    if (authorizationState == "authorizationStateClosed") {
        this->authorizationState = AuthorizationState::AuthorizationStateClosed;
        if (this->exitAfterClose) {
            qWarning() << "[UNIFIEDPUSH] TDLib chiuso: termino il processo";
            ::_exit(0);
        }
        LOG("Reloading TD Lib...");
        if (this->isRecycling) {
            // Strada C2: riavvio dell'intero processo (libera TUTTA la RAM). Il
            // "close" ha già flushato il DB. restartProcess() non ritorna se
            // l'execv riesce; se ritorna (fallito) proseguiamo qui sotto col
            // riciclo del solo client come fallback (che NON cancella il DB
            // perché isRecycling è ancora true).
            //
            // GUARD anti-freeze (2.8): se mentre il "close" era in volo l'utente
            // ha riattivato la UI (tap su notifica/icona → setUiVisible(true)
            // azzera uiHiddenSinceMs), NON fare l'execv: distruggerebbe la
            // finestra appena mostrata lasciando un daemon headless e una
            // superficie Wayland morta nel compositor = "freeze" che obbliga al
            // pkill. In quel caso saltiamo il restart e proseguiamo col riciclo
            // in-place del solo client (sotto): la finestra sopravvive e si
            // riconnette in pochi secondi. È un race raro (tap a cavallo del
            // tick dei 5 min), per questo la finestra è piccola ma reale.
            //
            // 30/09: e prima dell'execv la finestra va smontata, a schermo
            // spento. Vedi finishRecycleRestart().
            QString reason;
            if (this->recycleExecvIsSafe(false, &reason)) {
                for (QWindow *window : QGuiApplication::allWindows()) {
                    if (window->isVisible()) {
                        window->hide();
                    }
                }
                this->authorizationStateData = authorizationStateData;
                QTimer::singleShot(500, this, &TDLibWrapper::finishRecycleRestart);
                return;
            }
            qWarning() << "[RECYCLE]" << reason << "durante il riciclo: salto l'execv, riciclo in-place del solo client";
        }
        this->recreateClientAfterClose();
        this->isLoggingOut = false;
    }
    this->authorizationStateData = authorizationStateData;
    if (this->isRecycling) {
        if (this->authorizationState != AuthorizationState::AuthorizationReady) {
            // Riciclo silenzioso: gli stati intermedi (Closing/Closed/WaitTdlibParameters/…)
            // non vanno alla UI — la OverviewPage su Closed spingerebbe la pagina di
            // login. La QML vede solo il Ready finale, sul quale ricarica la chat
            // list via updateContent()/getChats() (il ChatListModel aggiorna in
            // place le chat già note, vedi handleChatDiscovered).
            return;
        }
        this->isRecycling = false;
        // Restituisci subito al kernel le pagine liberate dalla distruzione del
        // vecchio client: senza trim glibc le terrebbe nell'arena e la RSS non
        // scenderebbe (è il motivo per cui il daemon arrivava a 1.5 GB).
        malloc_trim(0);
        qWarning() << "[RECYCLE] completato: RSS" << currentRssKb()
                   << "kB (prima del riciclo" << this->rssBeforeRecycleKb << "kB)";
    }
    emit authorizationStateChanged(this->authorizationState, this->authorizationStateData);

}

// Seconda meta' del riciclo via execv, 500 ms dopo aver nascosto le finestre.
// L'execv chiude di colpo la connessione Wayland: se lipstick ha ancora la
// nostra finestra mappata (cover nello switcher) e in quel momento gestisce un
// cambio di geometria, dereferenzia una surface gia' distrutta e cade (visto
// il 29/09). Nascondere prima fa arrivare a lipstick un unmap ordinato, e il
// mezzo secondo di event loop lascia a qtwayland il tempo di spedirlo (flush
// all'aboutToBlock) e al compositor quello di togliere la WindowPixmapItem.
// Poi si ricontrolla tutto: se nel frattempo l'utente e' tornato (tap su
// icona/notifica rimostra la finestra) o lo schermo si e' acceso, niente execv.
// Niente processEvents fra il controllo e l'execv: un'attivazione D-Bus
// consegnata li' rimostrerebbe la finestra un attimo prima di ucciderla.
void TDLibWrapper::finishRecycleRestart()
{
    QString reason;
    if (this->recycleExecvIsSafe(true, &reason)) {
        this->restartProcess();
        // Se torniamo qui l'execv e' fallito: riciclo in-place.
    } else {
        qWarning() << "[RECYCLE]" << reason << "prima dell'execv: riciclo in-place del solo client";
    }
    this->recreateClientAfterClose();
    this->isLoggingOut = false;
}

void TDLibWrapper::handleOptionUpdated(const QString &optionName, const QVariant &optionValue)
{
    this->options.insert(optionName, optionValue);
    emit optionUpdated(optionName, optionValue);
    if (optionName == "my_id") {
        QString ownUserId = optionValue.toString();
        this->userInformation = this->getUserInformation(ownUserId);
        emit ownUserIdFound(ownUserId);

    }
}

void TDLibWrapper::handleConnectionStateChanged(const QString &connectionState)
{
    if (connectionState == "connectionStateConnecting") {
        this->connectionState = ConnectionState::Connecting;
    }
    if (connectionState == "connectionStateConnectingToProxy") {
        this->connectionState = ConnectionState::ConnectingToProxy;
    }
    if (connectionState == "connectionStateReady") {
        this->connectionState = ConnectionState::ConnectionReady;
        if (!this->proxiesRequested) {
            // Una volta connessi, carica la lista proxy in cache (serve a CallManager
            // per instradare le chiamate via SOCKS5 e alla UI delle impostazioni).
            this->proxiesRequested = true;
            this->getProxies();
        }
    }
    if (connectionState == "connectionStateUpdating") {
        this->connectionState = ConnectionState::Updating;
    }
    if (connectionState == "connectionStateWaitingForNetwork") {
        this->connectionState = ConnectionState::WaitingForNetwork;
        // TDLib aspetta solo perche' le abbiamo detto networkTypeNone: se Qt la rete
        // ormai la vede, glielo ridiciamo invece di aspettare un cambio che non arriva.
        // Anche a intervalli: al riavvio la rete puo' diventare attiva senza alcun
        // segnale di Qt (misurato sul POCO: 90 s fermi fino al cambio successivo).
        QTimer::singleShot(0, this, SLOT(recheckNetworkType()));
        networkWaitTimer->start();
    } else {
        networkWaitTimer->stop();
    }

    emit connectionStateChanged(this->connectionState);
}

void TDLibWrapper::handleUserUpdated(const QVariantMap &updatedUserInformation)
{
    QString updatedUserId = updatedUserInformation.value(ID).toString();
    if (updatedUserId == this->options.value("my_id").toString()) {
        LOG("Own user information updated :)");
        this->userInformation = updatedUserInformation;
        emit ownUserUpdated(updatedUserInformation);
    }
    LOG("User information updated:" << updatedUserInformation.value(USERNAMES).toMap().value(EDITABLE_USERNAME).toString() << updatedUserInformation.value(FIRST_NAME).toString() << updatedUserInformation.value(LAST_NAME).toString());
    updateUserInformation(updatedUserId, updatedUserInformation);
    emit userUpdated(updatedUserId, updatedUserInformation);
}

void TDLibWrapper::handleUserStatusUpdated(const QString &userId, const QVariantMap &userStatusInformation)
{
    if (userId == this->options.value("my_id").toString()) {
        LOG("Own user status information updated :)");
        this->userInformation.insert(STATUS, userStatusInformation);
    }
    QVariantMap updatedUserInformation = this->usersById.value(userId).toMap();
    if(updatedUserInformation[STATUS] == userStatusInformation) {
        return;
    }
    LOG("User status information updated:" << userId << userStatusInformation.value(_TYPE).toString());
    updatedUserInformation.insert(STATUS, userStatusInformation);
    updateUserInformation(userId, updatedUserInformation);
    emit userUpdated(userId, updatedUserInformation);
}

QString TDLibWrapper::primaryUsername(const QVariantMap &userInformation)
{
    const QVariantMap usernames = userInformation.value(USERNAMES).toMap();
    const QString editableUsername = usernames.value(EDITABLE_USERNAME).toString();
    if (!editableUsername.isEmpty()) {
        return editableUsername;
    }
    const QVariantList activeUsernames = usernames.value("active_usernames").toList();
    return activeUsernames.isEmpty() ? QString() : activeUsernames.first().toString();
}

void TDLibWrapper::updateUserInformation(const QString &userId, const QVariantMap &userInformation)
{
    this->usersById.insert(userId, userInformation);
    this->usersByName.insert(userInformation.value(USERNAMES).toMap().value(EDITABLE_USERNAME).toString(), userInformation);
    // Anche gli username attivi non modificabili (Fragment), altrimenti un link
    // user://<nome> a quell'utente non si risolve dalla cache.
    const QVariantList activeUsernames = userInformation.value(USERNAMES).toMap().value("active_usernames").toList();
    for (const QVariant &activeUsername : activeUsernames) {
        this->usersByName.insert(activeUsername.toString(), userInformation);
    }
}

void TDLibWrapper::handleFileUpdated(const QVariantMap &fileInformation)
{
    const int fileId = fileInformation.value(ID).toInt();
    bool customEmojiChanged = false;
    QSet<QString> affectedCustomEmojiIds;
    if (this->customEmojiFileIds.contains(fileId)) {
        const QString customEmojiIdByThumb = this->customEmojiByThumbnailFileId.value(fileId);
        if (!customEmojiIdByThumb.isEmpty()) {
            QVariantMap sticker = this->customEmojiById.value(customEmojiIdByThumb);
            if (!sticker.isEmpty()) {
                QVariantMap thumbnail = sticker.value("thumbnail").toMap();
                thumbnail.insert("file", fileInformation);
                sticker.insert("thumbnail", thumbnail);
                this->customEmojiById.insert(customEmojiIdByThumb, sticker);
                affectedCustomEmojiIds.insert(customEmojiIdByThumb);
                customEmojiChanged = true;
            }
        }
        // [2.8.8 perf] Lookup O(1) via indice inverso, invece della scansione lineare di
        // TUTTA customEmojiById a ogni file-update (era il collo di bottiglia del deep-scroll:
        // O(update x N_emoji) -> stutter da decine di secondi sul GUI thread nei canali pieni
        // di emoji custom). Vedi customEmojiByStickerFileId in tdlibwrapper.h.
        const QString customEmojiIdBySticker = this->customEmojiByStickerFileId.value(fileId);
        if (!customEmojiIdBySticker.isEmpty()) {
            QVariantMap sticker = this->customEmojiById.value(customEmojiIdBySticker);
            if (!sticker.isEmpty()) {
                sticker.insert("sticker", fileInformation);
                this->customEmojiById.insert(customEmojiIdBySticker, sticker);
                affectedCustomEmojiIds.insert(customEmojiIdBySticker);
                customEmojiChanged = true;
            }
        }
    }
    if (customEmojiChanged) {
        QListIterator<QString> affectedIterator(affectedCustomEmojiIds.values());
        while (affectedIterator.hasNext()) {
            emit customEmojiUpdated(affectedIterator.next());
        }
        emit customEmojiAssetsUpdated();
    }
    emit fileUpdated(fileId, fileInformation);
}

void TDLibWrapper::handleNewChatDiscovered(const QVariantMap &chatInformation)
{
    QString chatId = chatInformation.value(ID).toString();
    this->chats.insert(chatId, chatInformation);
    emit newChatDiscovered(chatId, chatInformation);
}

void TDLibWrapper::handleChatsReceived(const QVariantMap &chats)
{
    if (chats.value(_EXTRA).toString() == QStringLiteral("getSuitableDiscussionChats")) {
        emit suitableDiscussionChatsReceived(chats.value("chat_ids").toList());
    }
}

void TDLibWrapper::handleChatThemesUpdated(const QVariantList &themes)
{
    availableChatThemes = themes;
    emit availableChatThemesUpdated(themes);
}

void TDLibWrapper::handleTextCompositionStylesUpdated(const QVariantList &styles)
{
    textCompositionStyles = styles;
    emit textCompositionStylesUpdated(styles);
}

void TDLibWrapper::handleChatReceived(const QVariantMap &chatInformation)
{
    emit chatReceived(chatInformation);
    if (!this->activeChatSearchName.isEmpty()) {
        QVariantMap chatType = chatInformation.value(TYPE).toMap();
        ChatType receivedChatType = chatTypeFromString(chatType.value(_TYPE).toString());
        if (receivedChatType == ChatTypeBasicGroup) {
            LOG("Found basic group for active search" << this->activeChatSearchName);
            this->activeChatSearchName.clear();
            this->createBasicGroupChat(chatType.value("basic_group_id").toString(), "openDirectly");
        }
        if (receivedChatType == ChatTypeSupergroup) {
            LOG("Found supergroup for active search" << this->activeChatSearchName);
            this->activeChatSearchName.clear();
            this->createSupergroupChat(chatType.value("supergroup_id").toString(), "openDirectly");
        }
    }
}

void TDLibWrapper::handleUnreadMessageCountUpdated(const QVariantMap &messageCountInformation)
{
    if (messageCountInformation.value(CHAT_LIST_TYPE).toString() == CHAT_LIST_MAIN) {
        this->unreadMessageInformation = messageCountInformation;
        emit unreadMessageCountUpdated(messageCountInformation);
    }
}

void TDLibWrapper::handleUnreadChatCountUpdated(const QVariantMap &chatCountInformation)
{
    if (chatCountInformation.value(CHAT_LIST_TYPE).toString() == CHAT_LIST_MAIN) {
        this->unreadChatInformation = chatCountInformation;
        emit unreadChatCountUpdated(chatCountInformation);
    }
}

void TDLibWrapper::handleAvailableReactionsUpdated(qlonglong chatId, const QVariantMap &availableReactions)
{
    LOG("Updating available reactions for chat" << chatId << availableReactions);
    QString chatIdString = QString::number(chatId);
    QVariantMap chatInformation = this->getChat(chatIdString);
    chatInformation.insert(CHAT_AVAILABLE_REACTIONS, availableReactions);
    this->chats.insert(chatIdString, chatInformation);
    emit chatAvailableReactionsUpdated(chatId, availableReactions);

}

void TDLibWrapper::handleOkReceived(const QString &extra)
{
    // TDLib non emette updateChatPendingJoinRequests dopo un reject:
    // aggiorniamo la cache locale e rilanciamo il segnale così la banner
    // in ChatPage e la lista in ChatJoinRequestsPage restano coerenti.
    if (extra.startsWith(QStringLiteral("processChatJoinRequest:"))) {
        const QStringList parts = extra.split(QChar(':'));
        if (parts.size() == 3) {
            const QString chatIdString = parts.at(1);
            const qlonglong userId = parts.at(2).toLongLong();
            QVariantMap chatInformation = this->chats.value(chatIdString).toMap();
            if (!chatInformation.isEmpty()) {
                QVariantMap pendingJoinRequests = chatInformation.value(PENDING_JOIN_REQUESTS).toMap();
                QVariantList userIds = pendingJoinRequests.value(USER_IDS).toList();
                bool userWasListed = false;
                for (int i = userIds.size() - 1; i >= 0; --i) {
                    if (userIds.at(i).toLongLong() == userId) {
                        userIds.removeAt(i);
                        userWasListed = true;
                    }
                }
                int totalCount = qMax(0, pendingJoinRequests.value(TOTAL_COUNT).toInt() - 1);
                if (!userIds.isEmpty()) {
                    totalCount = qMax(totalCount, userIds.size());
                }
                pendingJoinRequests.insert(USER_IDS, userIds);
                pendingJoinRequests.insert(TOTAL_COUNT, totalCount);
                chatInformation.insert(PENDING_JOIN_REQUESTS, pendingJoinRequests);
                this->chats.insert(chatIdString, chatInformation);
                Q_UNUSED(userWasListed);
                emit chatPendingJoinRequestsUpdated(chatIdString.toLongLong(), pendingJoinRequests);
            }
        }
    }
    emit okReceived(extra);
}

void TDLibWrapper::handleChatPendingJoinRequestsUpdated(qlonglong chatId, const QVariantMap &pendingJoinRequests)
{
    LOG("Updating pending join requests for chat" << chatId << "count:" << pendingJoinRequests.value(TOTAL_COUNT).toInt());
    const QString chatIdString = QString::number(chatId);
    QVariantMap chatInformation = this->chats.value(chatIdString).toMap();
    if (chatInformation.isEmpty()) {
        LOG("Unable to cache pending join requests for unknown chat" << chatId);
    } else {
        chatInformation.insert(PENDING_JOIN_REQUESTS, pendingJoinRequests);
        this->chats.insert(chatIdString, chatInformation);
    }
    emit chatPendingJoinRequestsUpdated(chatId, pendingJoinRequests);
}

void TDLibWrapper::handleNewChatJoinRequest(qlonglong chatId, const QVariantMap &request, const QVariantMap &inviteLink)
{
    LOG("New chat join request for chat" << chatId << "user:" << request.value(USER_ID).toLongLong());
    const QString chatIdString = QString::number(chatId);
    QVariantMap chatInformation = this->chats.value(chatIdString).toMap();
    QVariantMap pendingJoinRequests = chatInformation.value(PENDING_JOIN_REQUESTS).toMap();
    QVariantList userIds = pendingJoinRequests.value(USER_IDS).toList();
    const qlonglong userId = request.value(USER_ID).toLongLong();
    bool userAlreadyPresent = false;
    if (userId > 0) {
        const int usersCount = userIds.size();
        for (int i = 0; i < usersCount; i++) {
            if (userIds.at(i).toLongLong() == userId) {
                userAlreadyPresent = true;
                break;
            }
        }
        if (!userAlreadyPresent) {
            userIds.prepend(userId);
            pendingJoinRequests.insert(USER_IDS, userIds);
        }
    }
    int totalCount = qMax(0, pendingJoinRequests.value(TOTAL_COUNT).toInt());
    if (userId <= 0 || !userAlreadyPresent) {
        totalCount += 1;
    }
    if (!userIds.isEmpty()) {
        totalCount = qMax(totalCount, userIds.size());
    }
    pendingJoinRequests.insert(TOTAL_COUNT, totalCount);
    if (chatInformation.isEmpty()) {
        LOG("Unable to cache new join request for unknown chat" << chatId);
    } else {
        chatInformation.insert(PENDING_JOIN_REQUESTS, pendingJoinRequests);
        this->chats.insert(chatIdString, chatInformation);
    }
    emit newChatJoinRequest(chatId, request, inviteLink);
    emit chatPendingJoinRequestsUpdated(chatId, pendingJoinRequests);
}

void TDLibWrapper::handleBasicGroupUpdated(qlonglong groupId, const QVariantMap &groupInformation)
{
    emit basicGroupUpdated(updateGroup(groupId, groupInformation, &basicGroups)->groupId);
    if (!this->activeChatSearchName.isEmpty() && this->activeChatSearchName == groupInformation.value(USERNAME).toString()) {
        LOG("Found basic group for active search" << this->activeChatSearchName);
        this->activeChatSearchName.clear();
        this->createBasicGroupChat(groupInformation.value(ID).toString(), "openDirectly");
    }
}

void TDLibWrapper::handleSuperGroupUpdated(qlonglong groupId, const QVariantMap &groupInformation)
{
    emit superGroupUpdated(updateGroup(groupId, groupInformation, &superGroups)->groupId);
    if (!this->activeChatSearchName.isEmpty() && this->activeChatSearchName == groupInformation.value(USERNAME).toString()) {
        LOG("Found supergroup for active search" << this->activeChatSearchName);
        this->activeChatSearchName.clear();
        this->createSupergroupChat(groupInformation.value(ID).toString(), "openDirectly");
    }
}

void TDLibWrapper::handleStickerSets(const QVariantList &stickerSets, const QString &stickerType)
{
    // Il fetch dei dettagli del singolo set è demandato a StickerManager
    // (vedi handleStickerSetsReceived), così può saltare i set già in
    // cache. Evita 56 round-trip TDLib sequenziali post-rimozione che
    // bloccavano la UI.
    emit this->stickerSetsReceived(stickerSets, stickerType);
}


void TDLibWrapper::handleCustomEmojiStickers(const QVariantList &stickers, const QString &extra)
{
    QString extraToken = extra;
    if (extraToken.startsWith("customEmoji:")) {
        extraToken = extraToken.mid(QStringLiteral("customEmoji:").length());
    }
    if (!extraToken.isEmpty()) {
        const QStringList requestedIds = extraToken.split(",", QString::SkipEmptyParts);
        QStringListIterator requestedIterator(requestedIds);
        while (requestedIterator.hasNext()) {
            this->pendingCustomEmojiRequests.remove(requestedIterator.next().trimmed());
        }
    }

    QSet<QString> updatedCustomEmojiIds;
    QListIterator<QVariant> stickersIterator(stickers);
    while (stickersIterator.hasNext()) {
        const QVariantMap sticker = stickersIterator.next().toMap();
        const QString customEmojiId = customEmojiIdFromSticker(sticker);
        this->upsertCustomEmojiFromSticker(sticker);
        if (!customEmojiId.isEmpty()) {
            updatedCustomEmojiIds.insert(customEmojiId);
            this->pendingCustomEmojiRequests.remove(customEmojiId);
        }
    }
    if (!updatedCustomEmojiIds.isEmpty()) {
        QListIterator<QString> updatedIterator(updatedCustomEmojiIds.values());
        while (updatedIterator.hasNext()) {
            emit customEmojiUpdated(updatedIterator.next());
        }
        emit customEmojiAssetsUpdated();
    }
}

void TDLibWrapper::upsertCustomEmojiFromSticker(const QVariantMap &sticker)
{
    const QString customEmojiId = customEmojiIdFromSticker(sticker);
    if (customEmojiId.isEmpty()) {
        return;
    }
    this->customEmojiById.insert(customEmojiId, sticker);

    const QVariantMap thumbnailFile = customEmojiThumbnailFileMap(sticker);
    const int thumbnailFileId = thumbnailFile.value(ID).toInt();
    if (thumbnailFileId > 0) {
        this->customEmojiByThumbnailFileId.insert(thumbnailFileId, customEmojiId);
        this->customEmojiFileIds.insert(thumbnailFileId);
        const QVariantMap thumbnailLocal = thumbnailFile.value("local").toMap();
        const bool hasThumbnailLocally = thumbnailLocal.value("is_downloading_completed").toBool()
                && !thumbnailLocal.value("path").toString().isEmpty();
        const bool canDownloadThumbnail = thumbnailFile.value("local").toMap().value("can_be_downloaded").toBool()
                || !thumbnailFile.value("remote").toMap().value(ID).toString().isEmpty();
        if (!hasThumbnailLocally && canDownloadThumbnail) {
            this->downloadFile(thumbnailFileId);
        }
    }

    const QVariantMap stickerFile = customEmojiStickerFileMap(sticker);
    const int stickerFileId = stickerFile.value(ID).toInt();
    if (stickerFileId > 0) {
        this->customEmojiFileIds.insert(stickerFileId);
        this->customEmojiByStickerFileId.insert(stickerFileId, customEmojiId);
        const QVariantMap stickerLocal = stickerFile.value("local").toMap();
        const bool hasStickerLocally = stickerLocal.value("is_downloading_completed").toBool()
                && !stickerLocal.value("path").toString().isEmpty();
        const bool canDownloadSticker = stickerFile.value("local").toMap().value("can_be_downloaded").toBool()
                || !stickerFile.value("remote").toMap().value(ID).toString().isEmpty();
        if (!hasStickerLocally && canDownloadSticker) {
            this->downloadFile(stickerFileId);
        }
    }
}
void TDLibWrapper::handleEmojiSearchCompleted(const QString &queryString, const QVariantList &resultList)
{
    LOG("Emoji search completed" << queryString);
    emit emojiSearchSuccessful(resultList);
}

void TDLibWrapper::handleOpenWithChanged()
{
    if (this->appSettings->getUseOpenWith()) {
        this->initializeOpenWith();
    } else {
        this->removeOpenWith();
    }
}

void TDLibWrapper::handleSecretChatReceived(qlonglong secretChatId, const QVariantMap &secretChat)
{
    this->secretChats.insert(secretChatId, secretChat);
    emit secretChatReceived(secretChatId, secretChat);
}

void TDLibWrapper::handleSecretChatUpdated(qlonglong secretChatId, const QVariantMap &secretChat)
{
    this->secretChats.insert(secretChatId, secretChat);
    emit secretChatUpdated(secretChatId, secretChat);
}

void TDLibWrapper::handleStorageOptimizerChanged()
{
    setOptionBoolean("use_storage_optimizer", appSettings->storageOptimizer());
}

void TDLibWrapper::handleErrorReceived(int code, const QString &message, const QString &extra)
{
    if (!extra.isEmpty()) {
        QStringList parts(extra.split(':'));
        if (parts.size() == 3 && parts.at(0) == QStringLiteral("getMessage")) {
            emit messageNotFound(parts.at(1).toLongLong(), parts.at(2).toLongLong());
        }
        // Bypass silenzioso degli errori per getChatScheduledMessages: la pagina
        // "Scheduled messages" globale lo invoca su TUTTE le chat e per i canali
        // dove non sei admin TDLib torna "Not enough rights to get scheduled
        // messages". Emettiamo un risultato vuoto con lo stesso extra così la
        // pagina può drenare pendingChats senza mostrare toast.
        if (extra.startsWith(QStringLiteral("getChatScheduledMessages:"))) {
            emit messagesReceivedWithExtra(QVariantList(), 0, extra);
            return;
        }
        // getForumTopicHistory non c'e' in tutti gli snapshot di TDLib 1.8.62 (le tre
        // architetture non sono compilate dallo stesso commit): l'errore non e' roba
        // da mostrare all'utente, e' il segnale per tornare a getChatHistory.
        if (parts.size() == 6 && parts.at(0) == QStringLiteral("getForumTopicHistory")) {
            qWarning() << "[TOPICHIST] getForumTopicHistory rifiutato:" << code << message << extra;
            emit forumTopicHistoryFailed(parts.at(1).toLongLong(), parts.at(2).toInt(),
                                         parts.at(3).toLongLong(), parts.at(4).toInt(),
                                         parts.at(5).toInt());
            return;
        }
    }
    emit errorReceived(code, message, extra);
}

void TDLibWrapper::handleMessageInformation(qlonglong chatId, qlonglong messageId, const QVariantMap &receivedInformation)
{
    QString extraInformation = receivedInformation.value(_EXTRA).toString();
    if (extraInformation.startsWith("getChatPinnedMessage:")) {
        emit chatPinnedMessageUpdated(chatId, messageId);
    }
    emit receivedMessage(chatId, messageId, receivedInformation);
}

void TDLibWrapper::handleMessageIsPinnedUpdated(qlonglong chatId, qlonglong messageId, bool isPinned)
{
    if (isPinned) {
        emit chatPinnedMessageUpdated(chatId, messageId);
    } else {
        emit chatPinnedMessageUpdated(chatId, 0);
        this->getChatPinnedMessage(chatId);
    }
    this->getMessage(chatId, messageId);
}

void TDLibWrapper::handleUserPrivacySettingRules(const QVariantMap &rules)
{
    QVariantList newGivenRules = rules.value("rules").toList();
    // If nothing (or something unsupported is sent out) it is considered to be restricted completely
    UserPrivacySettingRule newAppliedRule = UserPrivacySettingRule::RuleRestrictAll;
    QVariantList allowedUserIds;
    QVariantList restrictedUserIds;
    QListIterator<QVariant> givenRulesIterator(newGivenRules);
    while (givenRulesIterator.hasNext()) {
        const QVariantMap givenRuleMap = givenRulesIterator.next().toMap();
        const QString givenRule = givenRuleMap.value(_TYPE).toString();
        if (givenRule == "userPrivacySettingRuleAllowContacts") {
            newAppliedRule = UserPrivacySettingRule::RuleAllowContacts;
        }
        if (givenRule == "userPrivacySettingRuleAllowAll") {
            newAppliedRule = UserPrivacySettingRule::RuleAllowAll;
        }
        // "Solo i selezionati" / "Tutti tranne": conserva le liste utenti per il prefill.
        if (givenRule == "userPrivacySettingRuleAllowUsers") {
            allowedUserIds = givenRuleMap.value("user_ids").toList();
        }
        if (givenRule == "userPrivacySettingRuleRestrictUsers") {
            restrictedUserIds = givenRuleMap.value("user_ids").toList();
        }
    }
    UserPrivacySetting usedSetting = static_cast<UserPrivacySetting>(rules.value(_EXTRA).toInt());
    this->userPrivacySettingRules.insert(usedSetting, newAppliedRule);
    this->userPrivacySettingAllowedUserIds.insert(usedSetting, allowedUserIds);
    this->userPrivacySettingRestrictedUserIds.insert(usedSetting, restrictedUserIds);
    emit userPrivacySettingUpdated(usedSetting, newAppliedRule);
}

void TDLibWrapper::handleUpdatedUserPrivacySettingRules(const QVariantMap &updatedRules)
{
    QString rawSetting = updatedRules.value("setting").toMap().value(_TYPE).toString();
    UserPrivacySetting usedSetting = UserPrivacySetting::SettingUnknown;
    if (rawSetting == "userPrivacySettingAllowChatInvites") {
        usedSetting = UserPrivacySetting::SettingAllowChatInvites;
    }
    if (rawSetting == "userPrivacySettingAllowFindingByPhoneNumber") {
        usedSetting = UserPrivacySetting::SettingAllowFindingByPhoneNumber;
    }
    if (rawSetting == "userPrivacySettingShowLinkInForwardedMessages") {
        usedSetting = UserPrivacySetting::SettingShowLinkInForwardedMessages;
    }
    if (rawSetting == "userPrivacySettingShowPhoneNumber") {
        usedSetting = UserPrivacySetting::SettingShowPhoneNumber;
    }
    if (rawSetting == "userPrivacySettingShowProfilePhoto") {
        usedSetting = UserPrivacySetting::SettingShowProfilePhoto;
    }
    if (rawSetting == "userPrivacySettingShowStatus") {
        usedSetting = UserPrivacySetting::SettingShowStatus;
    }
    if (rawSetting == "userPrivacySettingAllowPrivateVoiceAndVideoNoteMessages") {
        usedSetting = UserPrivacySetting::SettingAllowPrivateVoiceAndVideoNoteMessages;
    }
    if (rawSetting == "userPrivacySettingAllowCalls") {
        usedSetting = UserPrivacySetting::SettingAllowCalls;
    }
    if (usedSetting != UserPrivacySetting::SettingUnknown) {
        QVariantMap rawRules = updatedRules.value("rules").toMap();
        rawRules.insert(_EXTRA, usedSetting);
        this->handleUserPrivacySettingRules(rawRules);
    }
}

void TDLibWrapper::handleSponsoredMessage(qlonglong chatId, const QVariantMap &message)
{
    switch (appSettings->getSponsoredMess()) {
    case AppSettings::SponsoredMessHandle:
        emit sponsoredMessageReceived(chatId, message);
        break;
    case AppSettings::SponsoredMessAutoView:
        LOG("Auto-viewing sponsored message");
        viewMessage(chatId, message.value(MESSAGE_ID).toULongLong(), false);
        break;
    case AppSettings::SponsoredMessIgnore:
        LOG("Ignoring sponsored message");
        break;
    }
}

void TDLibWrapper::handleActiveEmojiReactionsUpdated(const QStringList& emojis)
{
    if (activeEmojiReactions != emojis) {
        activeEmojiReactions = emojis;
        LOG(emojis.count() << "reaction(s) available");
        emit reactionsUpdated();
    }
}

void TDLibWrapper::handleNetworkConfigurationChanged(const QNetworkConfiguration &config)
{
    LOG("A network configuration changed: " << config.bearerTypeName() << config.state());
    LOG("Checking overall network state...");

    if (applyActiveNetworkType()) {
        networkNoneTimer->stop();
        return;
    }
    // networkTypeNone ferma TDLib ("Waiting for network") finche' non arriva un altro
    // setNetworkType. Una fotografia senza reti attive pero' capita anche con la rete
    // c'e': mentre il gestore di Qt si popola in un processo appena avviato (sveglia
    // UnifiedPush, avvio dalla notifica) o a meta' di un passaggio WiFi <-> mobile.
    // Se dopo quel momento non cambia piu' nulla, l'app resta ferma per sempre: un
    // tester l'ha visto aprendo dalla notifica (20/10/2026). Si conferma dopo un po'.
    if (!networkNoneTimer->isActive()) {
        qWarning() << "[NET] nessuna rete attiva secondo Qt:" << config.bearerTypeName() << config.state()
                   << "- riverifico fra" << networkNoneTimer->interval() << "ms";
        networkNoneTimer->start();
    }
}

void TDLibWrapper::confirmNetworkNone()
{
    if (applyActiveNetworkType()) {
        qWarning() << "[NET] la rete c'era: assenza solo momentanea";
        return;
    }
    qWarning() << "[NET] nessuna rete attiva confermata, configurazioni note"
               << networkConfigurationManager->allConfigurations().size();
    this->setNetworkType(NetworkType::None);
}

// Senza far partire "nessuna rete": serve solo a recuperare una rete comparsa dopo.
void TDLibWrapper::recheckNetworkType()
{
    if (applyActiveNetworkType()) {
        if (networkNoneTimer->isActive() || this->connectionState == ConnectionState::WaitingForNetwork) {
            qWarning() << "[NET] rete trovata dopo, ridetta a TDLib (stato" << this->connectionState << ")";
        }
        networkNoneTimer->stop();
    }
}

// Manda a TDLib il tipo della rete attiva; false se Qt non ne vede nessuna.
bool TDLibWrapper::applyActiveNetworkType()
{
    bool wifiFound = false;
    bool mobileFound = false;
    bool otherFound = false;

    QList<QNetworkConfiguration> activeConfigurations = networkConfigurationManager->allConfigurations(QNetworkConfiguration::Active);
    QListIterator<QNetworkConfiguration> configurationIterator(activeConfigurations);
    while (configurationIterator.hasNext()) {
        QNetworkConfiguration activeConfiguration = configurationIterator.next();
        if (activeConfiguration.bearerType() == QNetworkConfiguration::BearerWLAN
                || activeConfiguration.bearerType() == QNetworkConfiguration::BearerEthernet) {
            LOG("Active WiFi found...");
            wifiFound = true;
        } else if (activeConfiguration.bearerType() == QNetworkConfiguration::Bearer2G
                || activeConfiguration.bearerType() == QNetworkConfiguration::Bearer3G
                || activeConfiguration.bearerType() == QNetworkConfiguration::Bearer4G
                || activeConfiguration.bearerType() == QNetworkConfiguration::BearerCDMA2000
                || activeConfiguration.bearerType() == QNetworkConfiguration::BearerEVDO
                || activeConfiguration.bearerType() == QNetworkConfiguration::BearerHSPA
                || activeConfiguration.bearerType() == QNetworkConfiguration::BearerLTE
                || activeConfiguration.bearerType() == QNetworkConfiguration::BearerWCDMA) {
            LOG("Active mobile connection found...");
            mobileFound = true;
        } else {
            // Bearer sconosciuto (VPN, USB, Bluetooth...): prima finiva in "nessuna rete".
            LOG("Active connection of other type found:" << activeConfiguration.bearerTypeName());
            otherFound = true;
        }
    }
    if (wifiFound) {
        this->setNetworkType(NetworkType::WiFi);
    } else if (mobileFound) {
        this->setNetworkType(NetworkType::Mobile);
    } else if (otherFound || networkConfigurationManager->isOnline()) {
        this->setNetworkType(NetworkType::Other);
    } else {
        return false;
    }
    return true;
}

void TDLibWrapper::handleGetPageSourceFinished()
{
    LOG("TDLibWrapper::handleGetPageSourceFinished");
    QNetworkReply *reply = qobject_cast<QNetworkReply *>(sender());
    reply->deleteLater();
    if (reply->error() != QNetworkReply::NoError) {
        return;
    }

    QString requestAddress = reply->request().url().toString();

    QVariant contentTypeHeader = reply->header(QNetworkRequest::ContentTypeHeader);
    if (!contentTypeHeader.isValid()) {
        return;
    }
    LOG("Page source content type header: " + contentTypeHeader.toString());
    if (contentTypeHeader.toString().indexOf("text/html", 0, Qt::CaseInsensitive) == -1) {
        LOG(requestAddress + " is not HTML, not searching for TG URL...");
        return;
    }

    QString charset = "UTF-8";
    QRegularExpression charsetRegularExpression("charset\\s*\\=[\\s\\\"\\\']*([^\\s\\\"\\\'\\,>]*)");
    QRegularExpressionMatchIterator matchIterator = charsetRegularExpression.globalMatch(contentTypeHeader.toString());
    QStringList availableCharsets;
    while (matchIterator.hasNext()) {
        QRegularExpressionMatch nextMatch = matchIterator.next();
        QString currentCharset = nextMatch.captured(1).toUpper();
        LOG("Available page source charset: " << currentCharset);
        availableCharsets.append(currentCharset);
    }
    if (availableCharsets.size() > 0 && !availableCharsets.contains("UTF-8")) {
        // If we haven't received the requested UTF-8, we simply use the last one which we received in the header
        charset = availableCharsets.last();
    }
    LOG("Charset for " << requestAddress << ": " << charset);

    QByteArray rawDocument = reply->readAll();
    QTextCodec *codec = QTextCodec::codecForName(charset.toUtf8());
    if (codec == nullptr){
      return;
    }
    QString resultDocument = codec->toUnicode(rawDocument);
    QRegExp urlRegex("href\\=\"(tg\\:[^\"]+)\\\"");
    if (urlRegex.indexIn(resultDocument) != -1) {
        LOG("TG URL found: " + urlRegex.cap(1));
        emit tgUrlFound(urlRegex.cap(1));
    }
}

QVariantMap& TDLibWrapper::fillTdlibParameters(QVariantMap& parameters)
{
    parameters.insert("api_id", TDLIB_API_ID);
    parameters.insert("api_hash", TDLIB_API_HASH);
    parameters.insert("database_directory", QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + "/tdlib");
    bool onlineOnlyMode = this->appSettings->onlineOnlyMode();
    parameters.insert("use_file_database", !onlineOnlyMode);
    parameters.insert("use_chat_info_database", !onlineOnlyMode);
    parameters.insert("use_message_database", !onlineOnlyMode);
    parameters.insert("use_secret_chats", true);
    parameters.insert("system_language_code", QLocale::system().name());
    QSettings hardwareSettings("/etc/hw-release", QSettings::NativeFormat);
    parameters.insert("device_model", hardwareSettings.value("NAME", "Unknown Mobile Device").toString());
    parameters.insert("system_version", QSysInfo::prettyProductName());
    parameters.insert("application_version", QStringLiteral("RooTelegram " APP_VERSION));
    parameters.insert("enable_storage_optimizer", appSettings->storageOptimizer());
    // parameters.insert("use_test_dc", true);
    return parameters;
}

void TDLibWrapper::setInitialParameters()
{
    LOG("Sending initial parameters to TD Lib");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setTdlibParameters");
    // tdlibParameters were inlined between 1.8.5 and 1.8.6
    // See https://github.com/tdlib/td/commit/f6a2ecd
    if (versionNumber > VERSION_NUMBER(1,8,5)) {
        fillTdlibParameters(requestObject);
    } else {
        QVariantMap initialParameters;
        fillTdlibParameters(initialParameters);
        requestObject.insert("parameters", initialParameters);
    }
    this->sendRequest(requestObject);
}

void TDLibWrapper::setEncryptionKey()
{
    LOG("Setting database encryption key");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "checkDatabaseEncryptionKey");
    // see https://github.com/tdlib/td/issues/188#issuecomment-379536139
    requestObject.insert("encryption_key", "");
    this->sendRequest(requestObject);
}

void TDLibWrapper::setLogVerbosityLevel()
{
    // DIAGNOSI 2026-06-13: se RT_TDLIB_LOGFILE è settata, dirotta il log interno
    // di TDLib su file con verbosità alta — così il processo ri-exec'd (che si
    // bloccava prima di Ready) lascia traccia di DOVE si pianta. In release la
    // variabile non c'è e resta il comportamento normale (verbosità 1).
    const QByteArray logFile = qgetenv("RT_TDLIB_LOGFILE");
    if (!logFile.isEmpty()) {
        QVariantMap streamFile;
        streamFile.insert(_TYPE, "logStreamFile");
        streamFile.insert("path", QString::fromUtf8(logFile));
        streamFile.insert("max_file_size", 16 * 1024 * 1024);
        streamFile.insert("redirect_stderr", false);
        QVariantMap streamRequest;
        streamRequest.insert(_TYPE, "setLogStream");
        streamRequest.insert("log_stream", streamFile);
        this->sendRequest(streamRequest);
        QVariantMap verbRequest;
        verbRequest.insert(_TYPE, "setLogVerbosityLevel");
        verbRequest.insert("new_verbosity_level", 3);
        this->sendRequest(verbRequest);
        qWarning() << "[RECYCLE] TDLib log dirottato su" << logFile << "verbosità 3 (pid" << QCoreApplication::applicationPid() << ")";
        return;
    }
    LOG("Setting log verbosity level to errors only");
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setLogVerbosityLevel");
    requestObject.insert("new_verbosity_level", 1);
    this->sendRequest(requestObject);
}

void TDLibWrapper::initializeOpenWith()
{
    // L'handler degli schemi tg:/t.me è ora dichiarato direttamente in
    // /usr/share/applications/harbour-rootelegram.desktop (MimeType + X-Maemo-*)
    // ed è accompagnato dal servizio D-Bus /usr/share/dbus-1/services/
    // com.github.RootGPT_YouTube.rootelegram.service, entrambi spediti dall'RPM.
    //
    // Il vecchio approccio scriveva questi file a runtime in
    // ~/.local/share/applications (e .../dbus-1/services). Su SFOS 5.1 il
    // sandbox Sailjail NON whitelista quella cartella, quindi la scrittura
    // falliva in silenzio e i link di invito non si aprivano; su 5.0 funzionava
    // ma creava un handler doppione. Qui ci limitiamo a ripulire eventuali file
    // per-utente stale lasciati dalle versioni precedenti.
    LOG("open-with handler now shipped by RPM, cleaning up stale per-user files");
    removeOpenWith();
}

void TDLibWrapper::removeOpenWith()
{
    LOG("Remove stale per-user open-with files");
    const QString applicationsLocation(QStandardPaths::writableLocation(QStandardPaths::ApplicationsLocation));
    bool removedSomething = false;
    if (QFile::remove(applicationsLocation + "/harbour-rootelegram-open-url.desktop")) {
        removedSomething = true;
    }
    const QString dbusServicesLocation(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + "/dbus-1/services");
    QFile::remove(dbusServicesLocation + "/com.github.RootGPT_YouTube.rootelegram.service");
    // Residuo storico: bus name ibrido de.ygriega.rootelegram di versioni
    // pre-rinomina, che faceva fallire l'attivazione D-Bus al click sui link.
    QFile::remove(dbusServicesLocation + "/de.ygriega.rootelegram.service");
    if (removedSomething) {
        QProcess::startDetached("update-desktop-database " + applicationsLocation);
    }
}

void TDLibWrapper::loadActiveStories(const QString &listType)
{
    LOG("Loading active stories" << listType);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "loadActiveStories");
    QVariantMap storyList;
    storyList.insert(_TYPE, listType == QStringLiteral("archive") ? "storyListArchive" : "storyListMain");
    requestObject.insert("story_list", storyList);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getChatActiveStories(const QString &chatId)
{
    LOG("Getting chat active stories" << chatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getChatActiveStories");
    requestObject.insert("chat_id", chatId.toLongLong());
    this->sendRequest(requestObject);
}

void TDLibWrapper::getStory(const QString &storySenderChatId, int storyId, bool onlyLocal)
{
    // Su TDLib 1.8.62 il campo si chiama story_poster_chat_id (rinominato da
    // story_sender_chat_id in qualche versione 1.8.x). Verificato via strings.
    LOG("Getting story" << storySenderChatId << storyId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getStory");
    requestObject.insert("story_poster_chat_id", storySenderChatId.toLongLong());
    requestObject.insert("story_id", storyId);
    requestObject.insert("only_local", onlyLocal);
    this->sendRequest(requestObject);
}

void TDLibWrapper::viewStory(const QString &storySenderChatId, int storyId)
{
    // Su TDLib 1.8.62 (verificato via strings su libtdjson) la chiamata è
    // openStory (singolare). Non esiste viewStory né viewStories. Manteniamo
    // il nome QML-side per stabilità e mappiamo qui. Il campo è
    // story_poster_chat_id, non story_sender_chat_id.
    LOG("Opening story" << storySenderChatId << storyId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "openStory");
    requestObject.insert("story_poster_chat_id", storySenderChatId.toLongLong());
    requestObject.insert("story_id", storyId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getChatArchivedStories(const QString &chatId, int fromStoryId, int limit, const QString &extra)
{
    LOG("Getting chat archived stories" << chatId << fromStoryId << limit);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getChatArchivedStories");
    requestObject.insert("chat_id", chatId.toLongLong());
    requestObject.insert("from_story_id", fromStoryId);
    requestObject.insert("limit", limit);
    if (!extra.isEmpty()) {
        requestObject.insert(_EXTRA, extra);
    }
    this->sendRequest(requestObject);
}

void TDLibWrapper::getChatPostedToChatPageStories(const QString &chatId, int fromStoryId, int limit, const QString &extra)
{
    // Storie pubblicate sul profilo (chat page): equivalente di "Highlights"
    // sopravvissuti alle 24h. Funzione runtime verificata via strings sul
    // libtdjson 1.8.62 del device. Stessa shape di getChatArchivedStories.
    LOG("Getting chat posted-to-page stories" << chatId << fromStoryId << limit);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getChatPostedToChatPageStories");
    requestObject.insert("chat_id", chatId.toLongLong());
    requestObject.insert("from_story_id", fromStoryId);
    requestObject.insert("limit", limit);
    if (!extra.isEmpty()) {
        requestObject.insert(_EXTRA, extra);
    }
    this->sendRequest(requestObject);
}

namespace {
    // Costruisce privacy_settings per postStory: "everyone" oppure
    // "selected" con la lista di user_ids (int53).
    QVariantMap buildStoryPrivacySettings(const QString &mode, const QStringList &allowedUserIds)
    {
        QVariantMap privacy;
        if (mode == QStringLiteral("selected")) {
            QVariantList userIds;
            for (const QString &uid : allowedUserIds) {
                bool ok = false;
                qlonglong v = uid.toLongLong(&ok);
                if (ok && v != 0) userIds.append(v);
            }
            privacy.insert(_TYPE, "storyPrivacySettingsSelectedUsers");
            privacy.insert("user_ids", userIds);
        } else {
            privacy.insert(_TYPE, "storyPrivacySettingsEveryone");
        }
        return privacy;
    }
}

void TDLibWrapper::postStory(const QString &chatId, const QString &photoPath, const QString &caption, int activePeriod,
                             const QString &privacyMode, const QStringList &allowedUserIds,
                             bool allowScreenshots, bool postToProfile)
{
    // TDLib 1.8.62: la funzione è postStory (NON sendStory) e i campi sono
    // confermati via strings su libtdjson: content/privacy_settings/active_period/
    // is_posted_to_chat_page. Per ora solo foto (inputStoryContentPhoto).
    LOG("Posting story" << chatId << photoPath << privacyMode << allowedUserIds.size() << allowScreenshots << postToProfile);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "postStory");
    requestObject.insert(_EXTRA, "postStory");
    requestObject.insert("chat_id", chatId.toLongLong());

    QVariantMap inputFile;
    inputFile.insert(_TYPE, "inputFileLocal");
    inputFile.insert("path", photoPath);

    QVariantMap content;
    content.insert(_TYPE, "inputStoryContentPhoto");
    content.insert("photo", inputFile);
    content.insert("added_sticker_file_ids", QVariantList());
    requestObject.insert("content", content);

    QVariantMap formattedCaption;
    formattedCaption.insert(_TYPE, "formattedText");
    formattedCaption.insert("text", caption);
    formattedCaption.insert("entities", QVariantList());
    requestObject.insert("caption", formattedCaption);

    requestObject.insert("privacy_settings", buildStoryPrivacySettings(privacyMode, allowedUserIds));

    // active_period valido solo: 6h/12h/24h/48h. Default 24h.
    requestObject.insert("active_period", activePeriod > 0 ? activePeriod : 86400);
    requestObject.insert("is_posted_to_chat_page", postToProfile);
    requestObject.insert("protect_content", !allowScreenshots);
    this->sendRequest(requestObject);
}

void TDLibWrapper::postVideoStory(const QString &chatId, const QString &videoPath, double duration, const QString &caption, int activePeriod,
                                  const QString &privacyMode, const QStringList &allowedUserIds,
                                  bool allowScreenshots, bool postToProfile, double coverTimestamp)
{
    // TDLib 1.8.62 (campi verificati via strings su libtdjson): content =
    // inputStoryContentVideo video:InputFile duration:double cover_frame_timestamp:double
    // is_animation:Bool added_sticker_file_ids:vector<int32>. Attenzione: TDLib NON
    // transcodifica, il server rifiuta formati incompatibili o durata > 60s
    // (errore instradato via @extra="postStory", vedi StoriesPage onErrorReceived).
    LOG("Posting video story" << chatId << videoPath << duration << privacyMode << allowedUserIds.size() << allowScreenshots << postToProfile);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "postStory");
    requestObject.insert(_EXTRA, "postStory");
    requestObject.insert("chat_id", chatId.toLongLong());

    QVariantMap inputFile;
    inputFile.insert(_TYPE, "inputFileLocal");
    inputFile.insert("path", videoPath);

    QVariantMap content;
    content.insert(_TYPE, "inputStoryContentVideo");
    content.insert("video", inputFile);
    content.insert("duration", duration);
    // Fotogramma di copertina scelto dall'utente (secondi dall'inizio del video
    // GIA' tagliato).
    content.insert("cover_frame_timestamp", qBound(0.0, coverTimestamp, duration));
    content.insert("is_animation", false);
    content.insert("added_sticker_file_ids", QVariantList());
    requestObject.insert("content", content);

    QVariantMap formattedCaption;
    formattedCaption.insert(_TYPE, "formattedText");
    formattedCaption.insert("text", caption);
    formattedCaption.insert("entities", QVariantList());
    requestObject.insert("caption", formattedCaption);

    requestObject.insert("privacy_settings", buildStoryPrivacySettings(privacyMode, allowedUserIds));

    requestObject.insert("active_period", activePeriod > 0 ? activePeriod : 86400);
    requestObject.insert("is_posted_to_chat_page", postToProfile);
    requestObject.insert("protect_content", !allowScreenshots);
    this->sendRequest(requestObject);
}

void TDLibWrapper::deleteStory(const QString &storyPosterChatId, int storyId)
{
    // TDLib 1.8.62: deleteStory story_poster_chat_id:int53 story_id:int32 = Ok.
    LOG("Deleting story" << storyPosterChatId << storyId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "deleteStory");
    requestObject.insert("story_poster_chat_id", storyPosterChatId.toLongLong());
    requestObject.insert("story_id", storyId);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getStoryInteractions(int storyId, const QString &offset, int limit)
{
    // TDLib 1.8.62/1.8.64 (schema verificato): getStoryInteractions story_id:int32
    // query:string only_contacts:Bool prefer_forwards:Bool prefer_with_reaction:Bool
    // offset:string limit:int32 = StoryInteractions. Opera implicitamente sulle
    // storie del current user. La risposta `storyInteractions` non riporta lo
    // story_id, quindi lo veicoliamo via @extra per correlarla lato QML.
    LOG("Getting story interactions" << storyId << offset << limit);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getStoryInteractions");
    requestObject.insert(_EXTRA, "storyInteractions:" + QString::number(storyId));
    requestObject.insert("story_id", storyId);
    requestObject.insert("query", QString());
    requestObject.insert("only_contacts", false);
    requestObject.insert("prefer_forwards", false);
    requestObject.insert("prefer_with_reaction", false);
    requestObject.insert("offset", offset);
    requestObject.insert("limit", limit > 0 ? limit : 50);
    this->sendRequest(requestObject);
}

void TDLibWrapper::setStoryReaction(const QString &storyPosterChatId, int storyId, const QString &emoji, bool updateRecent)
{
    // TDLib 1.8.62: setStoryReaction story_poster_chat_id:int53 story_id:int32
    // reaction_type:ReactionType update_recent_reactions:Bool = Ok. reaction_type
    // null rimuove la reaction. Errori (es. emoji non valida) instradati via
    // @extra="storyReaction" → toast nel viewer.
    LOG("Setting story reaction" << storyPosterChatId << storyId << emoji);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setStoryReaction");
    requestObject.insert(_EXTRA, "storyReaction");
    requestObject.insert("story_poster_chat_id", storyPosterChatId.toLongLong());
    requestObject.insert("story_id", storyId);
    if (emoji.isEmpty()) {
        requestObject.insert("reaction_type", QVariant()); // null = rimuove
    } else {
        QVariantMap reactionType;
        reactionType.insert(_TYPE, "reactionTypeEmoji");
        reactionType.insert("emoji", emoji);
        requestObject.insert("reaction_type", reactionType);
    }
    requestObject.insert("update_recent_reactions", updateRecent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::sendStoryReply(const QString &storyPosterChatId, int storyId, const QString &message)
{
    // Reply privato a una storia altrui: sendMessage alla chat del poster con
    // reply_to = inputMessageReplyToStory (schema TL verificato). Per le storie
    // utente la chat è il poster stesso (chat_id == story_poster_chat_id).
    LOG("Sending story reply" << storyPosterChatId << storyId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "sendMessage");
    requestObject.insert(CHAT_ID, storyPosterChatId.toLongLong());

    QVariantMap replyTo;
    replyTo.insert(_TYPE, "inputMessageReplyToStory");
    replyTo.insert("story_poster_chat_id", storyPosterChatId.toLongLong());
    replyTo.insert("story_id", storyId);
    requestObject.insert(REPLY_TO, replyTo);

    QVariantMap inputMessageContent;
    inputMessageContent.insert(_TYPE, "inputMessageText");
    inputMessageContent.insert("text", formattedTextFromMessage(message));
    inputMessageContent.insert("disable_web_page_preview", false);
    requestObject.insert("input_message_content", inputMessageContent);
    this->sendRequest(requestObject);
}

void TDLibWrapper::setChatActiveStoriesList(const QString &chatId, const QString &listType)
{
    // TDLib 1.8.62: setChatActiveStoriesList chat_id:int53 story_list:StoryList = Ok.
    // Sposta le storie attive di una chat tra Main e Archived (lato utente).
    LOG("Setting chat active stories list" << chatId << listType);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "setChatActiveStoriesList");
    requestObject.insert(CHAT_ID, chatId.toLongLong());
    QVariantMap storyList;
    storyList.insert(_TYPE, listType == QStringLiteral("archive")
                            ? "storyListArchive" : "storyListMain");
    requestObject.insert("story_list", storyList);
    this->sendRequest(requestObject);
}

const TDLibWrapper::Group *TDLibWrapper::updateGroup(qlonglong groupId, const QVariantMap &groupInfo, QHash<qlonglong,Group*> *groups)
{
    Group* group = groups->value(groupId);
    if (!group) {
        group = new Group(groupId);
        groups->insert(groupId, group);
    }
    group->groupInfo = groupInfo;
    return group;
}

const TDLibWrapper::Group* TDLibWrapper::getGroup(qlonglong groupId) const
{
    if (groupId) {
        const Group* group = superGroups.value(groupId);
        return group ? group : basicGroups.value(groupId);
    }
    return Q_NULLPTR;
}

TDLibWrapper::ChatType TDLibWrapper::chatTypeFromString(const QString &type)
{
    return (type == QStringLiteral("chatTypePrivate")) ? ChatTypePrivate :
        (type == QStringLiteral("chatTypeBasicGroup")) ? ChatTypeBasicGroup :
        (type == QStringLiteral("chatTypeSupergroup")) ? ChatTypeSupergroup :
        (type == QStringLiteral("chatTypeSecret")) ?  ChatTypeSecret :
        ChatTypeUnknown;
}

TDLibWrapper::ChatMemberStatus TDLibWrapper::chatMemberStatusFromString(const QString &status)
{
    // Most common ones first
    return (status == QStringLiteral("chatMemberStatusMember")) ? ChatMemberStatusMember :
        (status == QStringLiteral("chatMemberStatusLeft")) ? ChatMemberStatusLeft :
        (status == QStringLiteral("chatMemberStatusCreator")) ? ChatMemberStatusCreator :
        (status == QStringLiteral("chatMemberStatusAdministrator")) ?  ChatMemberStatusAdministrator :
        (status == QStringLiteral("chatMemberStatusRestricted")) ? ChatMemberStatusRestricted :
        (status == QStringLiteral("chatMemberStatusBanned")) ?  ChatMemberStatusBanned :
                                                                ChatMemberStatusUnknown;
}

QStringList TDLibWrapper::supportedCallLibraryVersions()
{
    // Deve rispecchiare cio' che il tgcalls imbarcato sa DAVVERO parlare, dalla piu'
    // nuova alla piu' vecchia. Ci fermiamo a 9.0.0 per restare sul percorso nativo
    // `InstanceV2Impl` (7/8/9) e NON sulla reference impl basata su libwebrtc (10/11),
    // che pure e' registrata in `callmanager.cpp` e quindi presente in
    // `tgcalls::Meta::Versions()`.
    static const QStringList versions = QStringList()
            << QStringLiteral("9.0.0")
            << QStringLiteral("8.0.0")
            << QStringLiteral("7.0.0")
            << QStringLiteral("5.0.0")
            << QStringLiteral("2.7.7");
    return versions;
}

TDLibWrapper::SecretChatState TDLibWrapper::secretChatStateFromString(const QString &state)
{
    return (state == QStringLiteral("secretChatStateClosed")) ? SecretChatStateClosed :
        (state == QStringLiteral("secretChatStatePending")) ? SecretChatStatePending :
        (state == QStringLiteral("secretChatStateReady")) ? SecretChatStateReady :
        SecretChatStateUnknown;
}

TDLibWrapper::ChatMemberStatus TDLibWrapper::Group::chatMemberStatus() const
{
    const QString statusType(groupInfo.value(STATUS).toMap().value(_TYPE).toString());
    return statusType.isEmpty() ? ChatMemberStatusUnknown : chatMemberStatusFromString(statusType);
}

// ─── Forum Topics ────────────────────────────────────────────────────────────

void TDLibWrapper::switchChatList(int chatListType, int folderId)
{
    // chatListType: 0=main, 1=archive, 2=folder
    LOG("Switching chat list type" << chatListType << "folderId" << folderId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "loadChats");
    requestObject.insert("limit", INT_MAX);
    if (chatListType == 1) {
        QVariantMap chatList;
        chatList.insert(_TYPE, "chatListArchive");
        requestObject.insert("chat_list", chatList);
    } else if (chatListType == 2 && folderId > 0) {
        QVariantMap chatList;
        chatList.insert(_TYPE, "chatListFolder");
        chatList.insert("chat_folder_id", folderId);
        requestObject.insert("chat_list", chatList);
    } else {
        QVariantMap chatList;
        chatList.insert(_TYPE, "chatListMain");
        requestObject.insert("chat_list", chatList);
    }
    this->sendRequest(requestObject);
}

void TDLibWrapper::setChatArchived(qlonglong chatId, bool archived)
{
    // Sposta la chat tra lista principale e archivio (#4 v2.4). TDLib genererà gli
    // updateChatPosition per chatListMain (rimozione/aggiunta) e chatListArchive.
    LOG("Set chat archived" << chatId << archived);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "addChatToList");
    requestObject.insert(CHAT_ID, chatId);
    QVariantMap chatListMap;
    chatListMap.insert(_TYPE, archived ? "chatListArchive" : CHAT_LIST_MAIN);
    requestObject.insert("chat_list", chatListMap);
    this->sendRequest(requestObject);
}

void TDLibWrapper::getForumTopics(qlonglong chatId, const QString &query, qlonglong offsetDate, qlonglong offsetMessageId, qlonglong offsetMessageThreadId, int limit)
{
    LOG("Getting forum topics for chat" << chatId << "query:" << query);
    this->pendingForumTopicsChatId = chatId;
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getForumTopics");
    requestObject.insert(CHAT_ID, chatId);
    if (!query.isEmpty()) {
        requestObject.insert("query", query);
    }
    requestObject.insert("offset_date", offsetDate);
    requestObject.insert("offset_message_id", offsetMessageId);
    requestObject.insert("offset_forum_topic_id", offsetMessageThreadId);
    // Compatibilità con versioni TDLib che usano ancora message_thread_id
    requestObject.insert("offset_message_thread_id", offsetMessageThreadId);
    requestObject.insert("limit", limit);
    // Attribuzione via @extra: pendingForumTopicsChatId e' uno slot SINGOLO, quindi
    // due richieste concorrenti (es. il badge di piu' forum) si attribuirebbero a
    // vicenda. L'@extra viaggia con la risposta e non si puo' confondere.
    requestObject.insert(_EXTRA, QString("getForumTopics:%1").arg(chatId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::getForumTopic(qlonglong chatId, int forumTopicId)
{
        QVariantMap requestObject;
    requestObject.insert(_TYPE, "getForumTopic");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("forum_topic_id", forumTopicId);
    // Compatibilità con versioni TDLib che usano ancora message_thread_id
    requestObject.insert("message_thread_id", forumTopicId);
    requestObject.insert(_EXTRA, QString("getForumTopic:%1:%2").arg(chatId).arg(forumTopicId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::getMessageThreadHistory(qlonglong chatId, qlonglong messageThreadId, qlonglong fromMessageId, int offset, int limit)
{
        QVariantMap requestObject;
    if (messageThreadId == 1) {
        // Il topic General non supporta getMessageThreadHistory
        requestObject.insert(_TYPE, "getChatHistory");
        requestObject.insert(CHAT_ID, chatId);
        requestObject.insert("from_message_id", fromMessageId);
        requestObject.insert("offset", fromMessageId == 0 ? 0 : offset);
        requestObject.insert("limit", limit);
        requestObject.insert("only_local", false);
    } else {
        // getMessageThreadHistory: message_id è l'anchor nel thread
        requestObject.insert(_TYPE, "getMessageThreadHistory");
        requestObject.insert(CHAT_ID, chatId);
        requestObject.insert("message_id", messageThreadId);
        requestObject.insert("from_message_id", fromMessageId);
        requestObject.insert("offset", fromMessageId == 0 ? 0 : offset);
        requestObject.insert("limit", limit);
    }
    this->sendRequest(requestObject);
}

void TDLibWrapper::getForumTopicHistory(qlonglong chatId, int forumTopicId, qlonglong fromMessageId, int offset, int limit)
{
    LOG("Retrieving forum topic history" << chatId << forumTopicId << fromMessageId << offset << limit);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getForumTopicHistory");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("forum_topic_id", forumTopicId);
    requestObject.insert("from_message_id", fromMessageId);
    requestObject.insert("offset", fromMessageId == 0 ? 0 : offset);
    requestObject.insert("limit", limit);
    // I parametri viaggiano nell'@extra: se lo snapshot di TDLib non conosce questa
    // funzione l'errore torna con lo stesso @extra e possiamo rifare la richiesta
    // nel modo vecchio senza doverla ricordare da qualche parte.
    requestObject.insert(_EXTRA, QStringLiteral("getForumTopicHistory:%1:%2:%3:%4:%5")
                         .arg(chatId).arg(forumTopicId).arg(fromMessageId)
                         .arg(fromMessageId == 0 ? 0 : offset).arg(limit));
    this->sendRequest(requestObject);
}

void TDLibWrapper::markForumTopicAsRead(qlonglong chatId, int forumTopicId, qlonglong lastMessageId)
{
    LOG("Marking forum topic as read" << chatId << forumTopicId << lastMessageId);
    if (chatId == 0 || forumTopicId <= 0 || lastMessageId <= 0) {
        return;
    }
    // Marcare letto l'ULTIMO messaggio del topic con force_read segna letto tutto
    // cio' che lo precede nel topic: e' lo stesso meccanismo che la ChatPage usa
    // scorrendo, qui applicato in un colpo solo e senza entrare nel topic. Il
    // thread va passato esplicitamente: currentMessageThreadId qui e' quello della
    // chat eventualmente aperta, e non va toccato.
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "viewMessages");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert("message_thread_id", static_cast<qlonglong>(forumTopicId));
    requestObject.insert("force_read", true);
    QVariantMap sourceObject;
    sourceObject.insert(_TYPE, "messageSourceForumTopicHistory");
    requestObject.insert("source", sourceObject);
    QVariantList messageIds;
    messageIds.append(lastMessageId);
    requestObject.insert("message_ids", messageIds);
    requestObject.insert(_EXTRA, QStringLiteral("markForumTopicAsRead:%1:%2").arg(chatId).arg(forumTopicId));
    qWarning() << "[TOPICREAD] chat" << chatId << "topic" << forumTopicId << "fino a" << lastMessageId;
    this->sendRequest(requestObject);

    // Le menzioni e le reazioni non lette hanno contatori propri: senza queste due
    // il pallino del topic resterebbe acceso anche a messaggi tutti letti.
    QVariantMap mentionsObject;
    mentionsObject.insert(_TYPE, "readAllForumTopicMentions");
    mentionsObject.insert(CHAT_ID, chatId);
    mentionsObject.insert("forum_topic_id", forumTopicId);
    this->sendRequest(mentionsObject);

    QVariantMap reactionsObject;
    reactionsObject.insert(_TYPE, "readAllForumTopicReactions");
    reactionsObject.insert(CHAT_ID, chatId);
    reactionsObject.insert("forum_topic_id", forumTopicId);
    this->sendRequest(reactionsObject);
}

void TDLibWrapper::setCurrentMessageThreadId(qlonglong threadId)
{
    LOG("Setting current message thread ID:" << threadId);
    this->currentMessageThreadId = threadId;
}

void TDLibWrapper::setPendingScheduledSendDate(int sendDate)
{
    this->pendingScheduledSendDate = sendDate > 0 ? sendDate : 0;
}

void TDLibWrapper::getChatScheduledMessages(qlonglong chatId)
{
    LOG("Get chat scheduled messages" << chatId);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "getChatScheduledMessages");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(_EXTRA, QString("getChatScheduledMessages:%1").arg(chatId));
    this->sendRequest(requestObject);
}

void TDLibWrapper::editMessageSchedulingState(qlonglong chatId, qlonglong messageId, int sendDate)
{
    LOG("Edit message scheduling state" << chatId << messageId << "sendDate:" << sendDate);
    QVariantMap requestObject;
    requestObject.insert(_TYPE, "editMessageSchedulingState");
    requestObject.insert(CHAT_ID, chatId);
    requestObject.insert(MESSAGE_ID, messageId);
    if (sendDate > 0) {
        QVariantMap state;
        state.insert(_TYPE, "messageSchedulingStateSendAtDate");
        state.insert("send_date", sendDate);
        requestObject.insert("scheduling_state", state);
    }
    this->sendRequest(requestObject);
}

qlonglong TDLibWrapper::getCurrentMessageThreadId() const
{
    return this->currentMessageThreadId;
}

void TDLibWrapper::setCurrentChatIsForum(bool isForum)
{
    this->currentChatIsForum = isForum;
}

void TDLibWrapper::handleForumTopicsReceived(qlonglong chatId, const QVariantList &topics, int totalCount, qlonglong nextOffsetDate, qlonglong nextOffsetMessageId, qlonglong nextOffsetMessageThreadId)
{
    // TDLib non mette chat_id nella risposta: lo recuperiamo dall'@extra (via
    // receiver) e, solo se manca, ripieghiamo sullo slot singolo di prima.
    const qlonglong resolvedChatId = chatId != 0 ? chatId : pendingForumTopicsChatId;
    LOG("Forwarding forum topics for chat" << resolvedChatId << "count:" << totalCount);
    emit forumTopicsReceived(resolvedChatId, topics, totalCount, nextOffsetDate, nextOffsetMessageId, nextOffsetMessageThreadId);
}
