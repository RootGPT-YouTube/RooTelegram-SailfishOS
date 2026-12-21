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
#ifndef TDLIBWRAPPER_H
#define TDLIBWRAPPER_H

#include <QCoreApplication>
#include <QUrl>
#include <QNetworkRequest>
#include <QNetworkReply>
#include <QNetworkAccessManager>
#include <QNetworkConfigurationManager>
#include <QTimer>
#include <QHash>
#include <QSet>
#include <QByteArray>
#include <td/telegram/td_json_client.h>
#include "tdlibreceiver.h"
#include "dbusadaptor.h"
#include "dbusinterface.h"
#include "emojisearchworker.h"
#include "appsettings.h"
#include "mceinterface.h"

class TDLibWrapper : public QObject
{
    Q_OBJECT
    Q_PROPERTY(AuthorizationState authorizationState READ getAuthorizationState NOTIFY authorizationStateChanged)
    Q_PROPERTY(QVariantMap userInformation READ getUserInformation NOTIFY ownUserUpdated)

public:
    explicit TDLibWrapper(AppSettings *appSettings, MceInterface *mceInterface, QObject *parent = nullptr);
    ~TDLibWrapper();

    enum AuthorizationState {
        Closed,
        Closing,
        LoggingOut,
        AuthorizationReady,
        WaitCode,
        WaitEncryptionKey,
        WaitOtherDeviceConfirmation,
        WaitPassword,
        WaitPhoneNumber,
        WaitRegistration,
        WaitTdlibParameters,
        AuthorizationStateClosed,
        AuthorizationStateLoggingOut
    };
    Q_ENUM(AuthorizationState)

    enum ConnectionState {
        Connecting,
        ConnectingToProxy,
        ConnectionReady,
        Updating,
        WaitingForNetwork
    };
    Q_ENUM(ConnectionState)

    enum ChatType {
        ChatTypeUnknown,
        ChatTypePrivate,
        ChatTypeBasicGroup,
        ChatTypeSupergroup,
        ChatTypeSecret
    };
    Q_ENUM(ChatType)

    enum ChatMemberStatus {
        ChatMemberStatusUnknown,
        ChatMemberStatusCreator,
        ChatMemberStatusAdministrator,
        ChatMemberStatusMember,
        ChatMemberStatusRestricted,
        ChatMemberStatusLeft,
        ChatMemberStatusBanned
    };
    Q_ENUM(ChatMemberStatus)

    enum SecretChatState {
        SecretChatStateUnknown,
        SecretChatStateClosed,
        SecretChatStatePending,
        SecretChatStateReady,
    };
    Q_ENUM(SecretChatState)

    enum UserPrivacySetting {
        SettingAllowChatInvites,
        SettingAllowFindingByPhoneNumber,
        SettingShowLinkInForwardedMessages,
        SettingShowPhoneNumber,
        SettingShowProfilePhoto,
        SettingShowStatus,
        SettingAllowCalls,
        SettingAllowPrivateVoiceAndVideoNoteMessages,
        SettingUnknown
    };
    Q_ENUM(UserPrivacySetting)

    enum UserPrivacySettingRule {
        RuleAllowAll,
        RuleAllowContacts,
        RuleRestrictAll
    };
    Q_ENUM(UserPrivacySettingRule)

    enum NetworkType {
        Mobile,
        MobileRoaming,
        None,
        Other,
        WiFi
    };
    Q_ENUM(NetworkType)

    class Group {
    public:
        Group(qlonglong id) : groupId(id) { }
        ChatMemberStatus chatMemberStatus() const;
    public:
        const qlonglong groupId;
        QVariantMap groupInfo;
    };

    Q_INVOKABLE QString getVersion();
    Q_INVOKABLE TDLibWrapper::AuthorizationState getAuthorizationState();
    Q_INVOKABLE QVariantMap getAuthorizationStateData();
    Q_INVOKABLE TDLibWrapper::ConnectionState getConnectionState();
    Q_INVOKABLE QVariantMap getUserInformation();
    Q_INVOKABLE QVariantMap getUserInformation(const QString &userId);
    Q_INVOKABLE bool hasUserInformation(const QString &userId);
    Q_INVOKABLE QVariantMap getUserInformationByName(const QString &userName);
    // Username con cui menzionare un utente: editable_username, altrimenti il primo
    // degli active_usernames (gli username comprati su Fragment hanno editable vuoto).
    static QString primaryUsername(const QVariantMap &userInformation);
    Q_INVOKABLE UserPrivacySettingRule getUserPrivacySettingRule(UserPrivacySetting userPrivacySetting);
    Q_INVOKABLE QVariantList getUserPrivacySettingAllowedUserIds(UserPrivacySetting userPrivacySetting);
    Q_INVOKABLE QVariantList getUserPrivacySettingRestrictedUserIds(UserPrivacySetting userPrivacySetting);
    Q_INVOKABLE QVariantMap getUnreadMessageInformation();
    Q_INVOKABLE QVariantMap getUnreadChatInformation();
    Q_INVOKABLE QVariantMap getBasicGroup(qlonglong groupId) const;
    Q_INVOKABLE QVariantMap getSuperGroup(qlonglong groupId) const;
    Q_INVOKABLE QVariantMap getChat(const QString &chatId);
    // Sfondo predefinito delle chat per il tema chiaro o scuro (vuoto = nessuno).
    Q_INVOKABLE QVariantMap getDefaultBackground(bool forDarkTheme);
    Q_INVOKABLE QVariantMap getSecretChatFromCache(qlonglong secretChatId);
    Q_INVOKABLE QStringList getChatReactions(const QString &chatId);
    Q_INVOKABLE QString getOptionString(const QString &optionName);
    // subDir: sottocartella facoltativa (es. "RooTelegram" per le storie salvate).
    Q_INVOKABLE void copyFileToDownloads(const QString &filePath, bool openAfterCopy = false,
                                         const QString &subDir = QString());
    Q_INVOKABLE void copyFileToPictures(const QString &filePath, const QString &subDir = QString());
    Q_INVOKABLE void openFileOnDevice(const QString &filePath);
    Q_INVOKABLE void controlScreenSaver(bool enabled);
    Q_INVOKABLE bool getJoinChatRequested();
    Q_INVOKABLE void registerJoinChat();

    DBusAdaptor *getDBusAdaptor();

    // Direct TDLib functions
    Q_INVOKABLE void sendRequest(const QVariantMap &requestObject);
    Q_INVOKABLE void setAuthenticationPhoneNumber(const QString &phoneNumber);
    Q_INVOKABLE void requestQrCodeAuthentication();
    Q_INVOKABLE void setAuthenticationCode(const QString &authenticationCode);
    Q_INVOKABLE void setAuthenticationPassword(const QString &authenticationPassword);
    Q_INVOKABLE void registerUser(const QString &firstName, const QString &lastName);
    Q_INVOKABLE void logout();
    Q_INVOKABLE void getChats();
    Q_INVOKABLE void getChatFolders();
    Q_INVOKABLE void addChatToFolder(qlonglong chatId, int folderId);
    Q_INVOKABLE void removeChatFromFolder(qlonglong chatId, int folderId);
    Q_INVOKABLE void downloadFile(int fileId);
    Q_INVOKABLE void openChat(const QString &chatId);
    Q_INVOKABLE void closeChat(const QString &chatId);
    // [2.8.8 STRADA 1] Sfoltisce la cache file su disco (foto/video dei post scrollati)
    // e rilascia i relativi FileNode in RAM. Chiamata all'uscita dalla chat; throttle
    // interno (max una volta ogni 2 min). Complementa il non-decodificare-in-scroll.
    Q_INVOKABLE void optimizeStorage();
    // ANTI-RAM Strada C: la QML notifica quando la finestra è visibile/nascosta;
    // il riciclo del client TDLib parte solo a UI nascosta da un po'.
    Q_INVOKABLE void setUiVisible(bool visible);
    // Con UnifiedPush acceso il processo si chiude da solo a UI chiusa: il
    // riciclo anti-RAM (execv) non serve e non deve partire.
    void setMemoryRecycleEnabled(bool enabled);
    // Chiude TDLib (il DB viene scritto per bene) e poi termina il processo con
    // _exit: lo smontaggio normale di Qt con la finestra QML nascosta resta
    // appeso (visto il 18/10/2026: thread principale fermo su un futex). Usato
    // da UnifiedPushManager per chiudersi a UI chiusa.
    void closeAndExit();
    Q_INVOKABLE void joinChat(const QString &chatId);
    Q_INVOKABLE void leaveChat(const QString &chatId);
    Q_INVOKABLE void deleteChat(qlonglong chatId);
    Q_INVOKABLE void getChatHistory(qlonglong chatId, qlonglong fromMessageId = 0, int offset = -1, int limit = 50, bool onlyLocal = false);
    Q_INVOKABLE void viewMessage(qlonglong chatId, qlonglong messageId, bool force);
    // letto DA NOTIFICA (azione "mark-read"): niente stato della chat aperta
    void viewMessageFromNotification(qlonglong chatId, qlonglong messageId);
    Q_INVOKABLE void removeNotificationGroup(int notificationGroupId, int maxNotificationId);
    Q_INVOKABLE void sendChatAction(qlonglong chatId, const QString &action = "chatActionTyping");
    Q_INVOKABLE void pinMessage(const QString &chatId, const QString &messageId, bool disableNotification = false, bool onlyForSelf = false);
    Q_INVOKABLE void unpinMessage(const QString &chatId, const QString &messageId);
    Q_INVOKABLE void sendTextMessage(qlonglong chatId, const QString &message, qlonglong replyToMessageId = 0);
    Q_INVOKABLE void sendTextMessageWithEntities(qlonglong chatId, const QString &message, const QVariantList &messageEntities, qlonglong replyToMessageId = 0);
    Q_INVOKABLE void translateText(const QString &text, const QString &toLanguageCode);
    Q_INVOKABLE void translateMessageText(qlonglong chatId, qlonglong messageId, const QString &toLanguageCode);
    Q_INVOKABLE void translateMessageRichMessage(qlonglong chatId, qlonglong messageId, const QString &toLanguageCode);
    // 4.1 #2, «Traduci la chat»: come translateMessageText ma con un @extra suo
    // ("translateChat:<chat>:<msg>"), cosi' la risposta va al testo della bolla e
    // non al riquadro 🌐 del singolo messaggio.
    Q_INVOKABLE void translateChatMessage(qlonglong chatId, qlonglong messageId, const QString &toLanguageCode);
    Q_INVOKABLE void toggleChatIsTranslatable(qlonglong chatId, bool isTranslatable);
    // 4.1 #6, Editor IA. requestId lo sceglie chi chiama e torna nel segnale di risposta
    // (e nell'@extra degli errori: "aiCompose:<id>" / "aiFix:<id>").
    Q_INVOKABLE void composeTextWithAi(const QString &requestId, const QString &text, const QString &translateToLanguageCode, const QString &styleName, bool addEmojis);
    Q_INVOKABLE void fixTextWithAi(const QString &requestId, const QString &text);
    Q_INVOKABLE QVariantList getTextCompositionStyles() const;
    Q_INVOKABLE void createTextCompositionStyle(const QString &title, const QString &customEmojiId, const QString &prompt, bool showCreator);
    Q_INVOKABLE void deleteTextCompositionStyle(const QString &name);
    // Link t.me/addstyle/<nome>: prima search (mostra lo stile), poi add.
    Q_INVOKABLE void searchTextCompositionStyle(const QString &name);
    Q_INVOKABLE void addTextCompositionStyle(const QString &name);
    // Toglie dalla propria lista uno stile aggiunto da un link (non creato da noi).
    Q_INVOKABLE void removeTextCompositionStyle(const QString &name);
    Q_INVOKABLE void getMessageProperties(qlonglong chatId, qlonglong messageId);
    Q_INVOKABLE void sendPhotoMessage(qlonglong chatId, const QString &filePath, const QString &message, qlonglong replyToMessageId = 0);
    Q_INVOKABLE void sendPhotoAlbum(qlonglong chatId, const QStringList &filePaths, const QString &caption, qlonglong replyToMessageId = 0);
    Q_INVOKABLE void sendVideoMessage(qlonglong chatId, const QString &filePath, const QString &message, qlonglong replyToMessageId = 0, int duration = 0, int width = 0, int height = 0, const QString &thumbnailPath = QString(), int thumbnailWidth = 0, int thumbnailHeight = 0);
    Q_INVOKABLE void sendDocumentMessage(qlonglong chatId, const QString &filePath, const QString &message, qlonglong replyToMessageId = 0);
    Q_INVOKABLE void sendAnimationMessage(qlonglong chatId, const QString &filePath, const QString &message, qlonglong replyToMessageId = 0, int duration = 0, int width = 0, int height = 0);
    Q_INVOKABLE void sendVoiceNoteMessage(qlonglong chatId, const QString &filePath, const QString &message, qlonglong replyToMessageId = 0, int duration = 0);
    // Videomessaggio tondo: video quadrato di lato length, con la sua anteprima JPEG.
    Q_INVOKABLE void sendVideoNoteMessage(qlonglong chatId, const QString &filePath, qlonglong replyToMessageId, int duration, int length, const QString &thumbnailPath);
    Q_INVOKABLE void sendLocationMessage(qlonglong chatId, double latitude, double longitude, double horizontalAccuracy, qlonglong replyToMessageId = 0);
    // Live location: come sendLocationMessage ma con live_period > 0 (durata in
    // secondi, 60..86400). editLiveLocationMessage aggiorna la posizione del
    // messaggio live già inviato; stopLiveLocationMessage la interrompe (invia
    // editMessageLiveLocation con location null, semantica TDLib per "stop").
    Q_INVOKABLE void sendLiveLocationMessage(qlonglong chatId, double latitude, double longitude, double horizontalAccuracy, int livePeriod, qlonglong replyToMessageId = 0);
    Q_INVOKABLE void editLiveLocationMessage(qlonglong chatId, qlonglong messageId, double latitude, double longitude, double horizontalAccuracy);
    Q_INVOKABLE void stopLiveLocationMessage(qlonglong chatId, qlonglong messageId);
    Q_INVOKABLE void sendContactMessage(qlonglong chatId, const QString &firstName, const QString &lastName, const QString &phoneNumber, qlonglong replyToMessageId = 0);
    Q_INVOKABLE void sendStickerMessage(qlonglong chatId, const QString &fileId, qlonglong replyToMessageId = 0);
    Q_INVOKABLE void sendSavedAnimation(qlonglong chatId, const QString &fileId, qlonglong replyToMessageId = 0);
    // Articolo (messageRichMessage, TDLib 1.8.67, funzione Premium): `blocks` sono
    // gia' InputPageBlock costruiti da RichMessageComposerPage.qml.
    Q_INVOKABLE void sendRichMessage(qlonglong chatId, const QVariantList &blocks, qlonglong replyToMessageId = 0);
    Q_INVOKABLE void editRichMessage(const QString &chatId, const QString &messageId, const QVariantList &blocks);
    Q_INVOKABLE void sendPollMessage(qlonglong chatId, const QString &question, const QVariantList &options, bool anonymous, int correctOption, bool multiple, const QString &explanation, qlonglong replyToMessageId = 0);
    Q_INVOKABLE void forwardMessages(const QString &chatId, const QString &fromChatId, const QVariantList &messageIds, bool sendCopy, bool removeCaption);
    Q_INVOKABLE void getMessage(qlonglong chatId, qlonglong messageId);
    Q_INVOKABLE void recognizeSpeech(qlonglong chatId, qlonglong messageId);
    Q_INVOKABLE void getMessageLinkInfo(const QString &url, const QString &extra = "");
    Q_INVOKABLE void getExternalLinkInfo(const QString &url, const QString &extra = "");
    Q_INVOKABLE void getCallbackQueryAnswer(const QString &chatId, const QString &messageId, const QVariantMap &payload);
    Q_INVOKABLE void getChatPinnedMessage(qlonglong chatId);
    Q_INVOKABLE void getChatSponsoredMessage(qlonglong chatId);
    Q_INVOKABLE void setOptionInteger(const QString &optionName, int optionValue);
    Q_INVOKABLE void setOptionBoolean(const QString &optionName, bool optionValue);
    Q_INVOKABLE void setChatNotificationSettings(const QString &chatId, const QVariantMap &notificationSettings);
    Q_INVOKABLE void editMessageText(const QString &chatId, const QString &messageId, const QString &message);
    Q_INVOKABLE void editMessageTextWithEntities(const QString &chatId, const QString &messageId, const QString &message, const QVariantList &messageEntities);
    Q_INVOKABLE void editMessageCaption(const QString &chatId, const QString &messageId, const QString &caption);
    Q_INVOKABLE void editMessageCaptionWithEntities(const QString &chatId, const QString &messageId, const QString &caption, const QVariantList &messageEntities);
    Q_INVOKABLE void deleteMessages(const QString &chatId, const QVariantList messageIds, bool revoke = true);
    Q_INVOKABLE void deleteChatMessagesBySender(qlonglong chatId, qlonglong senderUserId);
    Q_INVOKABLE void banChatMember(qlonglong chatId, qlonglong userId, qlonglong bannedUntilDate = 0);
    Q_INVOKABLE void unbanChatMember(qlonglong chatId, qlonglong userId);
    Q_INVOKABLE void reportChatSpam(qlonglong chatId, const QVariantList &messageIds);
    Q_INVOKABLE void getMapThumbnailFile(const QString &chatId, double latitude, double longitude, int width, int height, const QString &extra);
    Q_INVOKABLE void getRecentStickers();
    Q_INVOKABLE void getSavedAnimations();
    Q_INVOKABLE void getInstalledStickerSets();
    Q_INVOKABLE void getInstalledCustomEmojiSets();
    Q_INVOKABLE void getStickerSet(const QString &setId, const QString &expectedType = QString());
    Q_INVOKABLE void getCustomEmojiStickers(const QVariantList &customEmojiIds, const QString &extra = QString());
    Q_INVOKABLE void ensureCustomEmoji(const QString &customEmojiId);
    Q_INVOKABLE QString getCustomEmojiPath(const QString &customEmojiId);
    Q_INVOKABLE QString getCustomEmojiFallback(const QString &customEmojiId);
    Q_INVOKABLE void cacheCustomEmojiFromSticker(const QVariantMap &sticker);
    Q_INVOKABLE bool isCustomEmojiFileId(int fileId) const;
    Q_INVOKABLE void getSupergroupMembers(const QString &groupId, int limit, int offset, const QString &filterType = QString(), const QString &extra = QString());
    Q_INVOKABLE void searchChatMembers(qlonglong chatId, const QString &query, int limit, const QString &extra = QString());
    Q_INVOKABLE void getChatEventLog(qlonglong chatId, qlonglong fromEventId = 0, int limit = 50);
    Q_INVOKABLE void getChatJoinRequests(qlonglong chatId, const QString &inviteLink = QString(), const QString &query = QString(), const QVariantMap &offsetRequest = QVariantMap(), int limit = 50);
    Q_INVOKABLE void processChatJoinRequest(qlonglong chatId, qlonglong userId, bool approve);
    Q_INVOKABLE void getGroupFullInfo(const QString &groupId, bool isSuperGroup);
    Q_INVOKABLE void getUserFullInfo(const QString &userId);
    Q_INVOKABLE void createVoiceCall(const QString &userId, bool isVideo = false);
    Q_INVOKABLE void acceptVoiceCall(qlonglong callId, bool isVideo = false);
    Q_INVOKABLE void discardVoiceCall(qlonglong callId, bool isDisconnected = false, int duration = 0, bool isVideo = false, qlonglong connectionId = 0);
    Q_INVOKABLE void sendCallSignalingData(qlonglong callId, const QByteArray &data);
    Q_INVOKABLE void createPrivateChat(const QString &userId, const QString &extra);
    Q_INVOKABLE void createNewSecretChat(const QString &userId, const QString &extra);
    Q_INVOKABLE void createSupergroupChat(const QString &supergroupId, const QString &extra);
    Q_INVOKABLE void createBasicGroupChat(const QString &basicGroupId, const QString &extra);
    Q_INVOKABLE void getGroupsInCommon(const QString &userId, int limit, int offset);
    Q_INVOKABLE void getUserProfilePhotos(const QString &userId, int limit, int offset);
    Q_INVOKABLE void setChatPermissions(const QString &chatId, const QVariantMap &chatPermissions);
    Q_INVOKABLE void setChatSlowModeDelay(const QString &chatId, int delay);
    Q_INVOKABLE void setChatDescription(const QString &chatId, const QString &description);
    Q_INVOKABLE void setChatTitle(const QString &chatId, const QString &title);
    Q_INVOKABLE void setChatPhoto(const QString &chatId, const QString &filePath);
    Q_INVOKABLE void setChatDiscussionGroup(qlonglong chatId, qlonglong discussionChatId);
    Q_INVOKABLE void getSuitableDiscussionChats();
    Q_INVOKABLE void getChatStatisticsUrl(qlonglong chatId, bool isDark = false);
    Q_INVOKABLE void setChatTheme(qlonglong chatId, const QString &themeName);
    Q_INVOKABLE QVariantList getAvailableChatThemes() const;
    Q_INVOKABLE void setBio(const QString &bio);
    Q_INVOKABLE void toggleSupergroupIsAllHistoryAvailable(const QString &groupId, bool isAllHistoryAvailable);
    Q_INVOKABLE void upgradeBasicGroupChatToSupergroupChat(qlonglong chatId);
    Q_INVOKABLE void setPollAnswer(const QString &chatId, qlonglong messageId, QVariantList optionIds);
    Q_INVOKABLE void stopPoll(const QString &chatId, qlonglong messageId);
    Q_INVOKABLE void getPollVoters(const QString &chatId, qlonglong messageId, int optionId, int limit, int offset, const QString &extra);
    Q_INVOKABLE void searchPublicChat(const QString &userName, bool doOpenOnFound);
    Q_INVOKABLE void joinChatByInviteLink(const QString &inviteLink);
    Q_INVOKABLE void getDeepLinkInfo(const QString &link);
    Q_INVOKABLE void getContacts();
    Q_INVOKABLE void getSecretChat(qlonglong secretChatId);
    Q_INVOKABLE void closeSecretChat(qlonglong secretChatId);
    Q_INVOKABLE void importContacts(const QVariantList &contacts);
    Q_INVOKABLE void searchChatMessages(qlonglong chatId, const QString &query, qlonglong fromMessageId = 0);
    Q_INVOKABLE void getPinnedMessages(qlonglong chatId, qlonglong messageThreadId = 0, qlonglong fromMessageId = 0, int limit = 50);
    Q_INVOKABLE void searchPublicChats(const QString &query);
    Q_INVOKABLE void searchMessages(const QString &query, const QString &offset = QString(), int limit = 50);
    Q_INVOKABLE void searchChatsOnServer(const QString &query, int limit = 50);
    Q_INVOKABLE void searchContacts(const QString &query, int limit = 100);
    Q_INVOKABLE void readAllChatMentions(qlonglong chatId);
    Q_INVOKABLE void readAllChatReactions(qlonglong chatId);
    Q_INVOKABLE void toggleChatIsMarkedAsUnread(qlonglong chatId, bool isMarkedAsUnread);
    Q_INVOKABLE void toggleChatIsPinned(qlonglong chatId, bool isPinned);
    Q_INVOKABLE void setChatDraftMessage(qlonglong chatId, qlonglong threadId, qlonglong replyToMessageId, const QString &draft);
    Q_INVOKABLE void getInlineQueryResults(qlonglong botUserId, qlonglong chatId, const QVariantMap &userLocation, const QString &query, const QString &offset, const QString &extra);
    Q_INVOKABLE void sendInlineQueryResultMessage(qlonglong chatId, qlonglong threadId, qlonglong replyToMessageId, const QString &queryId, const QString &resultId);
    Q_INVOKABLE void sendBotStartMessage(qlonglong botUserId, qlonglong chatId, const QString &parameter, const QString &extra);
    Q_INVOKABLE void cancelDownloadFile(int fileId);
    Q_INVOKABLE void cancelUploadFile(int fileId);
    Q_INVOKABLE void deleteFile(int fileId);
    Q_INVOKABLE void setName(const QString &firstName, const QString &lastName);
    Q_INVOKABLE void setUsername(const QString &userName);
    Q_INVOKABLE void setUserPrivacySettingRule(UserPrivacySetting setting, UserPrivacySettingRule rule);
    // allowOnly=true: consenti SOLO questi utenti (resto vietato) = "Solo i selezionati".
    // allowOnly=false: vieta questi utenti (resto consentito) = "Tutti tranne".
    Q_INVOKABLE void setUserPrivacySettingAllowedUsers(UserPrivacySetting setting, const QVariantList &userIds, bool allowOnly = true);
    Q_INVOKABLE void getUserPrivacySettingRules(UserPrivacySetting setting);
    Q_INVOKABLE void setProfilePhoto(const QString &filePath);
    Q_INVOKABLE void deleteProfilePhoto(const QString &profilePhotoId);
    Q_INVOKABLE void changeStickerSet(const QString &stickerSetId, bool isInstalled, const QString &stickerType = QStringLiteral("stickerTypeRegular"));
    void reorderInstalledStickerSets(const QString &stickerType, const QVariantList &stickerSetIds);
    Q_INVOKABLE void getActiveSessions();
    Q_INVOKABLE void terminateSession(const QString &sessionId);
    Q_INVOKABLE void getMessageAvailableReactions(qlonglong chatId, qlonglong messageId);
    Q_INVOKABLE void getMessageAddedReactions(qlonglong chatId, qlonglong messageId);
    Q_INVOKABLE void getMessageViewers(qlonglong chatId, qlonglong messageId);
    Q_INVOKABLE void getMessageThread(qlonglong chatId, qlonglong messageId);
    Q_INVOKABLE void getPageSource(const QString &address);
    Q_INVOKABLE void addMessageReaction(qlonglong chatId, qlonglong messageId, const QString &reaction);
    Q_INVOKABLE void removeMessageReaction(qlonglong chatId, qlonglong messageId, const QString &reaction);
    Q_INVOKABLE void setCustomEmojiReaction(qlonglong chatId, qlonglong messageId, const QString &customEmojiId, bool add);
    Q_INVOKABLE void setNetworkType(NetworkType networkType);
    Q_INVOKABLE void setInactiveSessionTtl(int days);

    // Proxy (anti-censura). TDLib persiste la lista nel suo DB.
    Q_INVOKABLE void getProxies();
    Q_INVOKABLE void addProxyMtproto(const QString &server, int port, const QString &secret, bool enable = true);
    Q_INVOKABLE void addProxySocks5(const QString &server, int port, const QString &username, const QString &password, bool enable = true);
    Q_INVOKABLE void addProxyHttp(const QString &server, int port, const QString &username, const QString &password, bool httpOnly, bool enable = true);
    Q_INVOKABLE void enableProxy(int proxyId);
    Q_INVOKABLE void disableProxy();
    Q_INVOKABLE void removeProxy(int proxyId);
    Q_INVOKABLE void pingProxy(int proxyId);
    Q_INVOKABLE QVariantList getCachedProxies() const;
    // Usato da CallManager: proxy SOCKS5 abilitato (l'unico tipo che tgcalls può usare per le chiamate), o vuoto.
    QVariantMap enabledSocks5Proxy() const;

    // Forum Topics (Telegram Supergroup Forums)
    Q_INVOKABLE void getForumTopics(qlonglong chatId, const QString &query = QString(), qlonglong offsetDate = 0, qlonglong offsetMessageId = 0, qlonglong offsetMessageThreadId = 0, int limit = 50);
    Q_INVOKABLE void switchChatList(int chatListType, int folderId = 0);
    // Archivia (archive=true → chatListArchive) o disarchivia (false → chatListMain)
    // una chat. #4 v2.4.
    Q_INVOKABLE void setChatArchived(qlonglong chatId, bool archived);
    Q_INVOKABLE void getForumTopic(qlonglong chatId, int forumTopicId);
    Q_INVOKABLE void getMessageThreadHistory(qlonglong chatId, qlonglong messageThreadId, qlonglong fromMessageId = 0, int offset = -1, int limit = 50);
    // Cronologia di UN SOLO topic di un forum, General compreso (TDLib 1.8.62).
    // getMessageThreadHistory non accetta il General (thread id 1), e ripiegare su
    // getChatHistory significa ricevere TUTTO il gruppo e filtrare a mano: nei forum
    // molto attivi un'intera pagina puo' essere di altri topic e la paginazione si
    // ferma. Qui e' TDLib a filtrare, quindi ogni pagina contiene solo il topic.
    Q_INVOKABLE void getForumTopicHistory(qlonglong chatId, int forumTopicId, qlonglong fromMessageId = 0, int offset = -1, int limit = 50);
    // Segna letto un INTERO topic senza aprirlo (long-press nella lista topic):
    // viewMessages sull'ultimo messaggio del topic con force_read, piu' la
    // pulizia di menzioni e reazioni non lette.
    Q_INVOKABLE void markForumTopicAsRead(qlonglong chatId, int forumTopicId, qlonglong lastMessageId);
    Q_INVOKABLE void setCurrentMessageThreadId(qlonglong threadId);
    Q_INVOKABLE void setPendingScheduledSendDate(int sendDate);
    Q_INVOKABLE void setPendingReplyQuote(const QString &text, int position);
    Q_INVOKABLE void getChatScheduledMessages(qlonglong chatId);
    Q_INVOKABLE void editMessageSchedulingState(qlonglong chatId, qlonglong messageId, int sendDate);
    Q_INVOKABLE qlonglong getCurrentMessageThreadId() const;
    Q_INVOKABLE void setCurrentChatIsForum(bool isForum);
    qlonglong getPendingForumTopicsChatId() const { return pendingForumTopicsChatId; }

    // Others (candidates for extraction ;))
    Q_INVOKABLE void searchEmoji(const QString &queryString);
    Q_INVOKABLE void initializeOpenWith();
    Q_INVOKABLE void removeOpenWith();

    // Stories
    Q_INVOKABLE void loadActiveStories(const QString &listType);
    Q_INVOKABLE void getChatActiveStories(const QString &chatId);
    Q_INVOKABLE void getStory(const QString &storySenderChatId, int storyId, bool onlyLocal = false);
    Q_INVOKABLE void viewStory(const QString &storySenderChatId, int storyId);
    Q_INVOKABLE void getChatArchivedStories(const QString &chatId, int fromStoryId = 0, int limit = 50, const QString &extra = QString());
    Q_INVOKABLE void getChatPostedToChatPageStories(const QString &chatId, int fromStoryId = 0, int limit = 50, const QString &extra = QString());
    Q_INVOKABLE void postStory(const QString &chatId, const QString &photoPath, const QString &caption = QString(), int activePeriod = 86400,
                               const QString &privacyMode = QStringLiteral("everyone"), const QStringList &allowedUserIds = QStringList(),
                               bool allowScreenshots = true, bool postToProfile = false);
    Q_INVOKABLE void postVideoStory(const QString &chatId, const QString &videoPath, double duration, const QString &caption = QString(), int activePeriod = 86400,
                                    const QString &privacyMode = QStringLiteral("everyone"), const QStringList &allowedUserIds = QStringList(),
                                    bool allowScreenshots = true, bool postToProfile = false, double coverTimestamp = 0.0);
    Q_INVOKABLE void deleteStory(const QString &storyPosterChatId, int storyId);
    Q_INVOKABLE void getStoryInteractions(int storyId, const QString &offset = QString(), int limit = 50);
    Q_INVOKABLE void setStoryReaction(const QString &storyPosterChatId, int storyId, const QString &emoji, bool updateRecent = true);
    Q_INVOKABLE void sendStoryReply(const QString &storyPosterChatId, int storyId, const QString &message);
    Q_INVOKABLE void setChatActiveStoriesList(const QString &chatId, const QString &listType);

public:
    const Group* getGroup(qlonglong groupId) const;
    static ChatType chatTypeFromString(const QString &type);
    static ChatMemberStatus chatMemberStatusFromString(const QString &status);
    static SecretChatState secretChatStateFromString(const QString &state);
    // Le versioni del runtime di chiamata che DICHIARIAMO a Telegram, dalla piu'
    // nuova alla piu' vecchia. ⛔ UNICA FONTE DI VERITA': la usa `buildCallProtocol()`
    // per annunciarle e `CallManager` per SCEGLIERE quale istanziare. Tenerle in due
    // posti diverse e' il difetto che questa funzione esiste per impedire (2.9.5).
    static QStringList supportedCallLibraryVersions();

signals:
    void versionDetected(const QString &version);
    void ownUserIdFound(const QString &ownUserId);
    void authorizationStateChanged(const TDLibWrapper::AuthorizationState &authorizationState, const QVariantMap &authorizationStateData);
    void optionUpdated(const QString &optionName, const QVariant &optionValue);
    void connectionStateChanged(const TDLibWrapper::ConnectionState &connectionState);
    void fileUpdated(int fileId, const QVariantMap &fileInformation);
    void newChatDiscovered(const QString &chatId, const QVariantMap &chatInformation);
    void unreadMessageCountUpdated(const QVariantMap &messageCountInformation);
    void unreadChatCountUpdated(const QVariantMap &chatCountInformation);
    void chatLastMessageUpdated(const QString &chatId, const QString &order, const QVariantMap &lastMessage);
    void chatOrderUpdated(const QString &chatId, const QString &order);
    void chatFolderPositionUpdated(const QString &chatId, int folderId, const QString &order, bool isPinned);
    void chatArchivePositionUpdated(qlonglong chatId, const QString &order, bool isPinned);
    void chatPinnedUpdated(qlonglong chatId, bool isPinned);
    void chatReadInboxUpdated(const QString &chatId, const QString &lastReadInboxMessageId, int unreadCount);
    void chatActionUpdated(const QString &chatId, qlonglong userId, const QString &action);
    void chatReadOutboxUpdated(const QString &chatId, const QString &lastReadOutboxMessageId);
    void chatAvailableReactionsUpdated(const qlonglong &chatId, const QVariantMap &availableReactions);
    void userUpdated(const QString &userId, const QVariantMap &userInformation);
    void ownUserUpdated(const QVariantMap &userInformation);
    void callUpdated(const QVariantMap &call);
    void callSignalingDataReceived(qlonglong callId, const QByteArray &data);
    void basicGroupUpdated(qlonglong groupId);
    void superGroupUpdated(qlonglong groupId);
    void chatOnlineMemberCountUpdated(const QString &chatId, int onlineMemberCount);
    void messagesReceived(const QVariantList &messages, int totalCount);
    void messagesReceivedWithExtra(const QVariantList &messages, int totalCount, const QString &extra);
    void messagesInChatsReceived(const QVariantList &messages, int totalCount, const QString &nextOffset);
    void pinnedMessagesReceived(qlonglong chatId, qlonglong messageThreadId, const QVariantList &messages);
    void sponsoredMessageReceived(qlonglong chatId, const QVariantMap &message);
    void messageLinkInfoReceived(const QString &url, const QVariantMap &messageLinkInfo, const QString &extra);
    void chatStatisticsUrlReceived(qlonglong chatId, const QString &url);
    void newMessageReceived(qlonglong chatId, const QVariantMap &message);
    void copyToDownloadsSuccessful(const QString &fileName, const QString &filePath);
    void copyToDownloadsError(const QString &fileName, const QString &filePath);
    void receivedMessage(qlonglong chatId, qlonglong messageId, const QVariantMap &message);
    void messageSendSucceeded(qlonglong messageId, qlonglong oldMessageId, const QVariantMap &message);
    void textTranslated(const QString &translatedText, const QString &toLanguageCode);
    void messageTextTranslated(qlonglong chatId, qlonglong messageId, const QString &translatedText);
    void messageRichMessageTranslated(qlonglong chatId, qlonglong messageId, const QVariantMap &richMessage);
    void chatMessageTranslated(qlonglong chatId, qlonglong messageId, const QVariantMap &formattedText);
    void aiTextComposed(const QString &requestId, const QString &text, const QVariantMap &formattedText);
    void aiTextFixed(const QString &requestId, const QVariantMap &fixedText);
    void textCompositionStylesUpdated(const QVariantList &styles);
    void textCompositionStyleReceived(const QVariantMap &style, const QString &extra);
    void messagePropertiesReceived(qlonglong chatId, qlonglong messageId, const QVariantMap &properties);
    void activeNotificationsUpdated(const QVariantList notificationGroups);
    void notificationGroupUpdated(const QVariantMap notificationGroupUpdate);
    void notificationUpdated(const QVariantMap updatedNotification);
    void chatNotificationSettingsUpdated(const QString &chatId, const QVariantMap chatNotificationSettings);
    void messageContentUpdated(qlonglong chatId, qlonglong messageId, const QVariantMap &newContent);
    void messageEditedUpdated(qlonglong chatId, qlonglong messageId, const QVariantMap &replyMarkup);
    void messagesDeleted(qlonglong chatId, const QList<qlonglong> &messageIds);
    void chatsReceived(const QVariantMap &chats);
    void chatReceived(const QVariantMap &chat);
    void secretChatReceived(qlonglong secretChatId, const QVariantMap &secretChat);
    void secretChatUpdated(qlonglong secretChatId, const QVariantMap &secretChat);
    void recentStickersUpdated(const QVariantList &stickerIds);
    void stickersReceived(const QVariantList &stickers);
    void savedAnimationsReceived(const QVariantList &animations);
    void installedStickerSetsUpdated(const QVariantList &stickerSetIds);
    void installedStickerSetsUpdatedByType(const QVariantList &stickerSetIds, const QString &stickerType);
    void stickerSetsReceived(const QVariantList &stickerSets, const QString &stickerType);
    void stickerSetReceived(const QVariantMap &stickerSet);
    void customEmojiStickersReceived(const QVariantList &stickers, const QString &extra);
    void customEmojiUpdated(const QString &customEmojiId);
    void customEmojiAssetsUpdated();
    void emojiSearchSuccessful(const QVariantList &result);
    void chatMembersReceived(const QString &extra, const QVariantList &members, int totalMembers);
    void chatEventLogReceived(qlonglong chatId, const QVariantList &events);
    void chatJoinRequestsReceived(qlonglong chatId, int totalCount, const QVariantList &requests);
    void chatPendingJoinRequestsUpdated(qlonglong chatId, const QVariantMap &pendingJoinRequests);
    void defaultBackgroundUpdated(bool forDarkTheme, const QVariantMap &background);
    void chatBackgroundUpdated(qlonglong chatId, const QVariantMap &chatBackground);
    void backgroundsReceived(const QVariantList &backgrounds, const QString &extra);
    void backgroundReceived(const QVariantMap &background, const QString &extra);
    void newChatJoinRequest(qlonglong chatId, const QVariantMap &request, const QVariantMap &inviteLink);
    void userFullInfoReceived(const QVariantMap &userFullInfo);
    void userFullInfoUpdated(const QString &userId, const QVariantMap &userFullInfo);
    void basicGroupFullInfoReceived(const QString &groupId, const QVariantMap &groupFullInfo);
    void supergroupFullInfoReceived(const QString &groupId, const QVariantMap &groupFullInfo);
    void basicGroupFullInfoUpdated(const QString &groupId, const QVariantMap &groupFullInfo);
    void supergroupFullInfoUpdated(const QString &groupId, const QVariantMap &groupFullInfo);
    void userProfilePhotosReceived(const QString &extra, const QVariantList &photos, int totalPhotos);
    void chatPermissionsUpdated(const QString &chatId, const QVariantMap &permissions);
    void chatPhotoUpdated(qlonglong chatId, const QVariantMap &photo);
    void chatTitleUpdated(const QString &chatId, const QString &title);
    void chatPinnedMessageUpdated(qlonglong chatId, qlonglong pinnedMessageId);
    void usersReceived(const QString &extra, const QVariantList &userIds, int totalUsers);
    void messageSendersReceived(const QString &extra, const QVariantList &senders, int totalUsers);
    void errorReceived(int code, const QString &message, const QString &extra);
    // getForumTopicHistory rifiutato da TDLib (snapshot che non lo conosce): porta
    // con se' i parametri della richiesta fallita, cosi' ChatModel puo' ripiegare
    // su getChatHistory senza mostrare un errore all'utente.
    void forumTopicHistoryFailed(qlonglong chatId, int forumTopicId, qlonglong fromMessageId, int offset, int limit);
    void contactsImported(const QVariantList &importerCount, const QVariantList &userIds);
    void messageNotFound(qlonglong chatId, qlonglong messageId);
    // Emesso a OGNI apertura di chat (openChat): ChatListModel azzera subito il
    // badge dei non letti della chat in home (vedi handleChatOpened).
    void chatOpened(qlonglong chatId);
    void chatIsMarkedAsUnreadUpdated(qlonglong chatId, bool chatIsMarkedAsUnread);
    void chatIsTranslatableUpdated(qlonglong chatId, bool isTranslatable);
    void chatDraftMessageUpdated(qlonglong chatId, const QVariantMap &draftMessage, const QString &order);
    void chatReplyMarkupUpdated(qlonglong chatId, const QVariantMap &replyMarkupMessage);
    void inlineQueryResults(const QString &inlineQueryId, const QString &nextOffset, const QVariantList &results, const QString &switchPmText, const QString &switchPmParameter, const QString &extra);
    void callbackQueryAnswer(const QString &text, bool alert, const QString &url);
    void userPrivacySettingUpdated(UserPrivacySetting setting, UserPrivacySettingRule rule);
    void messageInteractionInfoUpdated(qlonglong chatId, qlonglong messageId, const QVariantMap &updatedInfo);
    void okReceived(const QString &request);
    void sessionsReceived(int inactive_session_ttl_days, const QVariantList &sessions);
    void openFileExternally(const QString &filePath);
    void availableReactionsReceived(qlonglong messageId, const QStringList &reactions);
    void messageAddedReactionsReceived(qlonglong messageId, const QVariantList &reactions, int totalCount);
    void messageViewersReceived(qlonglong messageId, const QVariantList &viewers);
    void messageThreadInfoReceived(qlonglong chatId, qlonglong messageId, const QVariantMap &threadInfo);
    void forumTopicsReceived(qlonglong chatId, const QVariantList &topics, int totalCount, qlonglong nextOffsetDate, qlonglong nextOffsetMessageId, qlonglong nextOffsetMessageThreadId);
    void forumTopicReceived(qlonglong chatId, const QVariantMap &topic);
    void chatFoldersReceived(const QVariantList &folders);
    void chatFolderInfoReceived(const QVariantMap &folderInfo);
    void forumTopicInfoUpdated(qlonglong chatId, const QVariantMap &topicInfo);
    void forumTopicUpdated(qlonglong chatId, qlonglong threadId, qlonglong lastReadInboxMessageId, qlonglong lastReadOutboxMessageId, int unreadMentionCount);
    void chatUnreadMentionCountUpdated(qlonglong chatId, int unreadMentionCount);
    void chatUnreadReactionCountUpdated(qlonglong chatId, int unreadReactionCount);
    void messageUnreadReactionsUpdated(qlonglong chatId, qlonglong messageId, const QVariantList &unreadReactions, int unreadReactionCount);
    void tgUrlFound(const QString &tgUrl);
    void reactionsUpdated();
    void suitableDiscussionChatsReceived(const QVariantList &chatIds);
    void availableChatThemesUpdated(const QVariantList &themes);
    void chatActiveStoriesUpdated(const QVariantMap &activeStories);
    void activeStoryListReordered(const QString &listType, const QVariantList &chatActiveStoriesList);
    void storyListChatCountUpdated(const QString &listType, int chatCount);
    void storyReceived(const QVariantMap &story);
    void storyDeleted(qlonglong storySenderChatId, int storyId);
    void storiesListReceived(const QVariantList &stories, int totalCount, const QString &extra);
    void storyInteractionsReceived(int storyId, const QVariantList &interactions, int totalCount, int totalForwardCount, int totalReactionCount, const QString &nextOffset);
    void proxiesReceived(const QVariantList &proxies);
    void proxyAdded(const QVariantMap &proxy);
    void proxyPinged(int proxyId, double seconds);

public slots:
    void handleVersionDetected(const QString &version);
    // ANTI-RAM Strada C (vedi checkMemoryRecycle in tdlibwrapper.cpp)
    void checkMemoryRecycle();
    void handleCallStateForRecycle(const QVariantMap &call);
    void handleDisplayStatusForRecycle(const QString &status);
    void handleAuthorizationStateChanged(const QString &authorizationState, const QVariantMap authorizationStateData);
    void handleOptionUpdated(const QString &optionName, const QVariant &optionValue);
    void handleConnectionStateChanged(const QString &connectionState);
    void handleUserUpdated(const QVariantMap &updatedUserInformation);
    void handleUserStatusUpdated(const QString &userId, const QVariantMap &userStatusInformation);
    void handleFileUpdated(const QVariantMap &fileInformation);
    void handleNewChatDiscovered(const QVariantMap &chatInformation);
    void handleChatReceived(const QVariantMap &chatInformation);
    void handleUnreadMessageCountUpdated(const QVariantMap &messageCountInformation);
    void handleUnreadChatCountUpdated(const QVariantMap &chatCountInformation);
    void handleAvailableReactionsUpdated(qlonglong chatId, const QVariantMap &availableReactions);
    void handleChatFolderEdit(const QVariantMap &folder, qlonglong chatId, int folderId, bool add);
    void handleChatPendingJoinRequestsUpdated(qlonglong chatId, const QVariantMap &pendingJoinRequests);
    void handleDefaultBackgroundUpdated(bool forDarkTheme, const QVariantMap &background);
    void handleChatBackgroundUpdated(qlonglong chatId, const QVariantMap &chatBackground);
    void handleNewChatJoinRequest(qlonglong chatId, const QVariantMap &request, const QVariantMap &inviteLink);
    void handleBasicGroupUpdated(qlonglong groupId, const QVariantMap &groupInformation);
    void handleSuperGroupUpdated(qlonglong groupId, const QVariantMap &groupInformation);
    void handleStickerSets(const QVariantList &stickerSets, const QString &stickerType);
    void handleCustomEmojiStickers(const QVariantList &stickers, const QString &extra);
    void handleEmojiSearchCompleted(const QString &queryString, const QVariantList &resultList);
    void handleOpenWithChanged();
    void handleSecretChatReceived(qlonglong secretChatId, const QVariantMap &secretChat);
    void handleSecretChatUpdated(qlonglong secretChatId, const QVariantMap &secretChat);
    void handleStorageOptimizerChanged();
    void handleErrorReceived(int code, const QString &message, const QString &extra);
    void handleOkReceived(const QString &extra);
    void handleMessageInformation(qlonglong chatId, qlonglong messageId, const QVariantMap &receivedInformation);
    void handleMessageIsPinnedUpdated(qlonglong chatId, qlonglong messageId, bool isPinned);
    void handleUserPrivacySettingRules(const QVariantMap &rules);
    void handleUpdatedUserPrivacySettingRules(const QVariantMap &updatedRules);
    void handleSponsoredMessage(qlonglong chatId, const QVariantMap &message);
    void handleNetworkConfigurationChanged(const QNetworkConfiguration &config);
    void confirmNetworkNone();
    void recheckNetworkType();
    void handleActiveEmojiReactionsUpdated(const QStringList& emojis);
    void handleForumTopicsReceived(qlonglong chatId, const QVariantList &topics, int totalCount, qlonglong nextOffsetDate, qlonglong nextOffsetMessageId, qlonglong nextOffsetMessageThreadId);
    void handleGetPageSourceFinished();
    void handleChatsReceived(const QVariantMap &chats);
    void handleChatThemesUpdated(const QVariantList &themes);
    void handleTextCompositionStylesUpdated(const QVariantList &styles);
    void handleProxiesReceived(const QVariantList &proxies);
    void handleProxyPinged(const QString &extra, double seconds);

private:
    void setOption(const QString &name, const QString &type, const QVariant &value);
    void setInitialParameters();
    void setEncryptionKey();
    void setLogVerbosityLevel();
    QVariantMap &fillTdlibParameters(QVariantMap &parameters);
    const Group *updateGroup(qlonglong groupId, const QVariantMap &groupInfo, QHash<qlonglong,Group*> *groups);
    QVariantMap newSendMessageRequest(qlonglong chatId, qlonglong replyToMessageId);
    void applyPendingScheduling(QVariantMap &request);
    void applyPendingReplyQuote(QVariantMap &replyTo);
    void initializeTDLibReceiver();
    void updateUserInformation(const QString &userId, const QVariantMap &userInformation);
    void upsertCustomEmojiFromSticker(const QVariantMap &sticker);
    bool applyActiveNetworkType();

private:
    void *tdLibClient;
    QNetworkAccessManager *manager;
    QNetworkConfigurationManager *networkConfigurationManager;
    // "Nessuna rete" si manda a TDLib solo se dura: vedi handleNetworkConfigurationChanged.
    QTimer *networkNoneTimer;
    // Finche' TDLib e' in "Waiting for network" si ricontrolla la rete ogni 5 s.
    QTimer *networkWaitTimer;
    AppSettings *appSettings;
    MceInterface *mceInterface;
    TDLibReceiver *tdLibReceiver;
    DBusInterface *dbusInterface;
    QString versionString;
    TDLibWrapper::AuthorizationState authorizationState;
    QVariantMap authorizationStateData;
    TDLibWrapper::ConnectionState connectionState;
    QVariantMap options;
    QVariantList proxies;   // cache della lista proxy (per CallManager + UI)
    bool proxiesRequested = false;
    QVariantMap userInformation;
    QMap<UserPrivacySetting, UserPrivacySettingRule> userPrivacySettingRules;
    QMap<UserPrivacySetting, QVariantList> userPrivacySettingAllowedUserIds;
    QMap<UserPrivacySetting, QVariantList> userPrivacySettingRestrictedUserIds;
    QVariantMap usersById;
    QVariantMap usersByName;
    QVariantMap chats;
    QVariantMap defaultBackgroundLight;
    QVariantMap defaultBackgroundDark;
    QMap<qlonglong, QVariantMap> secretChats;
    QHash<QString, QVariantMap> customEmojiById;
    QHash<int, QString> customEmojiByThumbnailFileId;
    // [2.8.8 perf] Indice inverso fileId-sticker -> customEmojiId. Senza, handleFileUpdated
    // scandiva LINEARMENTE tutta customEmojiById a ogni file-update di un'emoji custom:
    // nei canali pieni di emoji custom/premium (Durov's) la mappa cresce a migliaia e
    // ogni update diventava O(N) -> tempesta di QVariantMap::value sul GUI thread =
    // stutter da decine di secondi nel deep-scroll. Con l'indice il lookup torna O(1).
    QHash<int, QString> customEmojiByStickerFileId;
    QSet<QString> pendingCustomEmojiRequests;
    QSet<int> customEmojiFileIds;
    QVariantMap unreadMessageInformation;
    QVariantMap unreadChatInformation;
    QHash<qlonglong,Group*> basicGroups;
    QHash<qlonglong,Group*> superGroups;
    EmojiSearchWorker emojiSearchWorker;
    QStringList activeEmojiReactions;
    QVariantList availableChatThemes;
    QVariantList textCompositionStyles;

    int versionNumber;
    QString activeChatSearchName;
    bool joinChatRequested;
    bool isLoggingOut;
    qlonglong currentMessageThreadId;
    bool currentChatIsForum;
    qlonglong pendingForumTopicsChatId;
    int pendingScheduledSendDate;
    // Citazione (quote) di una porzione del messaggio a cui si risponde: stato
    // one-shot iniettato nel prossimo inputMessageReplyToMessage, come lo scheduling.
    QString pendingReplyQuoteText;
    int pendingReplyQuotePosition = -1;
    bool pendingReplyQuoteSet = false;

    // ANTI-RAM Strada C: opzioni TDLib per-client da riapplicare anche dopo il riciclo
    void applyAntiRamOptions();
    // ANTI-RAM Strada C2: riavvio dell'intero PROCESSO via execv (libera davvero
    // tutta la RAM, cosa che il riciclo del solo client NON faceva). Non ritorna
    // se ha successo; ritorna solo se execv fallisce (→ fallback al riciclo client).
    void restartProcess();
    // Crash di lipstick del 29/09 (execv con la finestra ancora sullo switcher,
    // 6 s dopo l'accensione dello schermo): l'execv si fa solo a schermo spento
    // e con la finestra gia' smontata. Vedi finishRecycleRestart().
    bool recycleExecvIsSafe(bool checkWindows, QString *reason) const;
    void finishRecycleRestart();
    void recreateClientAfterClose();
    int displayState;             // -1 sconosciuto (niente MCE), 0 spento, 1 acceso/dimmed
    qint64 displayChangedMs;
    bool isRecycling;
    bool memoryRecycleEnabled;
    bool exitAfterClose;
    qint64 uiHiddenSinceMs;       // 0 = UI visibile
    bool callOngoing;
    qint64 recycleRssThresholdKb;
    qint64 recycleHiddenGraceMs;
    qint64 rssBeforeRecycleKb;

};

#endif // TDLIBWRAPPER_H
