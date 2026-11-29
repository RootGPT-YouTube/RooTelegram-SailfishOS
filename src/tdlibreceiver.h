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
#ifndef TDLIBRECEIVER_H
#define TDLIBRECEIVER_H

#include <QHash>
#include <QVariantMap>
#include <QByteArray>
#include <QThread>
#include <QJsonDocument>
#include <QJsonObject>
#include <td/telegram/td_json_client.h>

class TDLibReceiver : public QThread
{
    Q_OBJECT
    void run() Q_DECL_OVERRIDE {
        receiverLoop();
    }
public:
    explicit TDLibReceiver(void *tdLibClient, QObject *parent = nullptr);
    void setActive(bool active);

signals:
    void versionDetected(const QString &version);
    void authorizationStateChanged(const QString &authorizationState, const QVariantMap &authorizationStateData);
    void optionUpdated(const QString &optionName, const QVariant &optionValue);
    void connectionStateChanged(const QString &connectionState);
    void userUpdated(const QVariantMap &userInformation);
    void userStatusUpdated(const QString &userId, const QVariantMap &userStatusInformation);
    void fileUpdated(const QVariantMap &fileInformation);
    void callUpdated(const QVariantMap &call);
    void callSignalingDataReceived(qlonglong callId, const QByteArray &data);
    void newChatDiscovered(const QVariantMap &chatInformation);
    void unreadMessageCountUpdated(const QVariantMap &messageCountInformation);
    void unreadChatCountUpdated(const QVariantMap &chatCountInformation);
    void chatLastMessageUpdated(const QString &chatId, const QString &order, const QVariantMap &lastMessage);
    void chatOrderUpdated(const QString &chatId, const QString &order);
    void chatPinnedUpdated(qlonglong chatId, bool isPinned);
    void chatFolderPositionUpdated(const QString &chatId, int folderId, const QString &order, bool isPinned);
    // #4 v2.4: posizione in archivio (chatListArchive). order vuoto = uscita dall'archivio.
    void chatArchivePositionUpdated(qlonglong chatId, const QString &order, bool isPinned);
    void chatReadInboxUpdated(const QString &chatId, const QString &lastReadInboxMessageId, int unreadCount);
    void chatActionUpdated(const QString &chatId, qlonglong userId, const QString &action);
    void chatReadOutboxUpdated(const QString &chatId, const QString &lastReadOutboxMessageId);
    void chatAvailableReactionsUpdated(const qlonglong &chatId, const QVariantMap &availableReactions);
    void basicGroupUpdated(qlonglong groupId, const QVariantMap &groupInformation);
    void superGroupUpdated(qlonglong groupId, const QVariantMap &groupInformation);
    void chatOnlineMemberCountUpdated(const QString &chatId, int onlineMemberCount);
    void forumTopicsReceived(qlonglong chatId, const QVariantList &topics, int totalCount, qlonglong nextOffsetDate, qlonglong nextOffsetMessageId, qlonglong nextOffsetMessageThreadId);
    void forumTopicReceived(qlonglong chatId, const QVariantMap &topic);
    void forumTopicInfoUpdated(qlonglong chatId, const QVariantMap &topicInfo);
    void forumTopicUpdated(qlonglong chatId, qlonglong threadId, qlonglong lastReadInboxMessageId, qlonglong lastReadOutboxMessageId, int unreadMentionCount);
    void chatFoldersReceived(const QVariantList &folders);
    void chatFolderInfoReceived(const QVariantMap &folderInfo);
    void chatFolderEditReceived(const QVariantMap &folder, qlonglong chatId, int folderId, bool add);
    void messagesReceived(const QVariantList &messages, int totalCount);
    void messagesReceivedWithExtra(const QVariantList &messages, int totalCount, const QString &extra);
    void messagesInChatsFound(const QVariantList &messages, int totalCount, const QString &nextOffset);
    void pinnedMessagesFound(qlonglong chatId, qlonglong messageThreadId, const QVariantList &messages);
    void messageLinkInfoReceived(const QString &url, const QVariantMap &messageLinkInfo, const QString &extra);
    void chatStatisticsUrlReceived(qlonglong chatId, const QString &url);
    void sponsoredMessageReceived(qlonglong chatId, const QVariantMap &message);
    void newMessageReceived(qlonglong chatId, const QVariantMap &message);
    void messageInformation(qlonglong chatId, qlonglong messageId, const QVariantMap &message);
    void messageSendSucceeded(qlonglong messageId, qlonglong oldMessageId, const QVariantMap &message);
    void activeNotificationsUpdated(const QVariantList notificationGroups);
    void notificationGroupUpdated(const QVariantMap notificationGroupUpdate);
    void notificationUpdated(const QVariantMap updatedNotification);
    void chatNotificationSettingsUpdated(const QString &chatId, const QVariantMap updatedChatNotificationSettings);
    void messageContentUpdated(qlonglong chatId, qlonglong messageId, const QVariantMap &newContent);
    void messageEditedUpdated(qlonglong chatId, qlonglong messageId, const QVariantMap &replyMarkup);
    void messagesDeleted(qlonglong chatId, const QList<qlonglong> &messageIds);
    void chats(const QVariantMap &chats);
    void chat(const QVariantMap &chats);
    void recentStickersUpdated(const QVariantList &stickerIds);
    void stickers(const QVariantList &stickers);
    void savedAnimations(const QVariantList &animations);
    void installedStickerSetsUpdated(const QVariantList &stickerSetIds);
    void installedStickerSetsUpdatedByType(const QVariantList &stickerSetIds, const QString &stickerType);
    void stickerSets(const QVariantList &stickerSets, const QString &stickerType);
    void stickerSet(const QVariantMap &stickerSet);
    void customEmojiStickers(const QVariantList &stickers, const QString &extra);
    void chatMembers(const QString &extra, const QVariantList &members, int totalMembers);
    void chatEventLogReceived(qlonglong chatId, const QVariantList &events);
    void chatJoinRequests(qlonglong chatId, int totalCount, const QVariantList &requests);
    void chatPendingJoinRequestsUpdated(qlonglong chatId, const QVariantMap &pendingJoinRequests);
    // Sfondi delle chat (tema Classic): predefinito per tema chiaro/scuro, sfondo
    // della singola chat, elenco degli sfondi installati, sfondo appena creato.
    void defaultBackgroundUpdated(bool forDarkTheme, const QVariantMap &background);
    void chatBackgroundUpdated(qlonglong chatId, const QVariantMap &chatBackground);
    void backgroundsReceived(const QVariantList &backgrounds, const QString &extra);
    void backgroundReceived(const QVariantMap &background, const QString &extra);
    void newChatJoinRequest(qlonglong chatId, const QVariantMap &request, const QVariantMap &inviteLink);
    void userFullInfo(const QVariantMap &userFullInfo);
    void userFullInfoUpdated(const QString &userId, const QVariantMap &userFullInfo);
    void basicGroupFullInfo(const QString &groupId, const QVariantMap &groupFullInfo);
    void basicGroupFullInfoUpdated(const QString &groupId, const QVariantMap &groupFullInfo);
    void supergroupFullInfo(const QString &groupId, const QVariantMap &groupFullInfo);
    void supergroupFullInfoUpdated(const QString &groupId, const QVariantMap &groupFullInfo);
    void userProfilePhotos(const QString &extra, const QVariantList &photos, int totalPhotos);
    void chatPermissionsUpdated(const QString &chatId, const QVariantMap &chatPermissions);
    void chatPhotoUpdated(qlonglong chatId, const QVariantMap &photo);
    void chatTitleUpdated(const QString &chatId, const QString &title);
    void chatPinnedMessageUpdated(qlonglong chatId, qlonglong pinnedMessageId);
    void messageIsPinnedUpdated(qlonglong chatId, qlonglong messageId, bool isPinned);
    void usersReceived(const QString &extra, const QVariantList &senders, int totalUsers);
    void messageSendersReceived(const QString &extra, const QVariantList &userIds, int totalUsers);
    void errorReceived(const int code, const QString &message, const QString &extra);
    void secretChat(qlonglong secretChatId, const QVariantMap &secretChat);
    void secretChatUpdated(qlonglong secretChatId, const QVariantMap &secretChat);
    void contactsImported(const QVariantList &importerCount, const QVariantList &userIds);
    void chatIsMarkedAsUnreadUpdated(qlonglong chatId, bool chatIsMarkedAsUnread);
    void chatIsTranslatableUpdated(qlonglong chatId, bool isTranslatable);
    void chatDraftMessageUpdated(qlonglong chatId, const QVariantMap &draftMessage, const QString &order);
    // La tastiera personalizzata di un bot e' della CHAT: il messaggio che la porta
    // (vuoto = tastiera tolta).
    void chatReplyMarkupUpdated(qlonglong chatId, const QVariantMap &replyMarkupMessage);
    void inlineQueryResults(const QString &inlineQueryId, const QString &nextOffset, const QVariantList &results, const QString &switchPmText, const QString &switchPmParameter, const QString &extra);
    void callbackQueryAnswer(const QString &text, bool alert, const QString &url);
    void userPrivacySettingRules(const QVariantMap &rules);
    void userPrivacySettingRulesUpdated(const QVariantMap &updatedRules);
    void messageInteractionInfoUpdated(qlonglong chatId, qlonglong messageId, const QVariantMap &updatedInfo);
    void okReceived(const QString &request);
    void sessionsReceived(int inactive_session_ttl_days, const QVariantList &sessions);
    void availableReactionsReceived(qlonglong messageId, const QStringList &reactions);
    void messageAddedReactionsReceived(qlonglong messageId, const QVariantList &reactions, int totalCount);
    void messageViewersReceived(qlonglong messageId, const QVariantList &viewers);
    void messageThreadInfoReceived(qlonglong chatId, qlonglong messageId, const QVariantMap &threadInfo);
    void chatUnreadMentionCountUpdated(qlonglong chatId, int unreadMentionCount);
    void chatUnreadReactionCountUpdated(qlonglong chatId, int unreadReactionCount);
    void messageUnreadReactionsUpdated(qlonglong chatId, qlonglong messageId, const QVariantList &unreadReactions, int unreadReactionCount);
    void activeEmojiReactionsUpdated(const QStringList& emojis);
    void chatThemesUpdated(const QVariantList &themes);
    void chatActiveStoriesUpdated(const QVariantMap &activeStories);
    void activeStoryListReordered(const QString &listType, const QVariantList &chatActiveStoriesList);
    void storyListChatCountUpdated(const QString &listType, int chatCount);
    void storyReceived(const QVariantMap &story);
    void storyDeleted(qlonglong storySenderChatId, int storyId);
    void storiesListReceived(const QVariantList &stories, int totalCount, const QString &extra);
    void storyInteractionsReceived(int storyId, const QVariantList &interactions, int totalCount, int totalForwardCount, int totalReactionCount, const QString &nextOffset);
    void textTranslated(const QString &translatedText, const QString &toLanguageCode);
    void messageTextTranslated(qlonglong chatId, qlonglong messageId, const QString &translatedText);
    void messageRichMessageTranslated(qlonglong chatId, qlonglong messageId, const QVariantMap &richMessage);
    void chatMessageTranslated(qlonglong chatId, qlonglong messageId, const QVariantMap &formattedText);
    void aiTextComposed(const QString &requestId, const QString &text, const QVariantMap &formattedText);
    void aiTextFixed(const QString &requestId, const QVariantMap &fixedText);
    void textCompositionStylesUpdated(const QVariantList &styles);
    void textCompositionStyleReceived(const QVariantMap &style, const QString &extra);
    void messagePropertiesReceived(qlonglong chatId, qlonglong messageId, const QVariantMap &properties);
    void proxiesReceived(const QVariantList &proxies);
    void proxyAdded(const QVariantMap &proxy);
    void proxyPinged(const QString &extra, double seconds);

private:
    typedef void (TDLibReceiver::*Handler)(const QVariantMap &);

    QHash<QString, Handler> handlers;
    void *tdLibClient;
    bool isActive;

private:
    static const QVariantList cleanupList(const QVariantList& list, bool *updated = Q_NULLPTR);
    static const QVariantMap cleanupMap(const QVariantMap& data, bool *updated = Q_NULLPTR);
    void receiverLoop();
    void ok(const QVariantMap &receivedInformation);
    void processReceivedDocument(const QJsonDocument &receivedJsonDocument);
    void processUpdateOption(const QVariantMap &receivedInformation);
    void processUpdateAuthorizationState(const QVariantMap &receivedInformation);
    void processUpdateConnectionState(const QVariantMap &receivedInformation);
    void processUpdateUser(const QVariantMap &receivedInformation);
    void processUpdateUserStatus(const QVariantMap &receivedInformation);
    void processUpdateFile(const QVariantMap &receivedInformation);
    void processFile(const QVariantMap &receivedInformation);
    void processUpdateCall(const QVariantMap &receivedInformation);
    void processUpdateNewCallSignalingData(const QVariantMap &receivedInformation);
    void processUpdateNewChat(const QVariantMap &receivedInformation);
    void processUpdateUnreadMessageCount(const QVariantMap &receivedInformation);
    void processUpdateUnreadChatCount(const QVariantMap &receivedInformation);
    void processUpdateChatLastMessage(const QVariantMap &receivedInformation);
    void processUpdateChatOrder(const QVariantMap &receivedInformation);
    void processUpdateChatPosition(const QVariantMap &receivedInformation);
    void processUpdateChatReadInbox(const QVariantMap &receivedInformation);
    void processUpdateChatReadOutbox(const QVariantMap &receivedInformation);
    void processUpdateChatAvailableReactions(const QVariantMap &receivedInformation);
    void processUpdateBasicGroup(const QVariantMap &receivedInformation);
    void processUpdateSuperGroup(const QVariantMap &receivedInformation);
    void processChatOnlineMemberCountUpdated(const QVariantMap &receivedInformation);
    void processMessages(const QVariantMap &receivedInformation);
    void processFoundChatMessages(const QVariantMap &receivedInformation);
    void processFoundMessages(const QVariantMap &receivedInformation);
    void processSponsoredMessage(const QVariantMap &receivedInformation);
    void processSponsoredMessages(const QVariantMap &receivedInformation);
    void processUpdateNewMessage(const QVariantMap &receivedInformation);
    void processMessage(const QVariantMap &receivedInformation);
    void processMessageLinkInfo(const QVariantMap &receivedInformation);
    void processHttpUrl(const QVariantMap &receivedInformation);
    void processMessageSendSucceeded(const QVariantMap &receivedInformation);
    void processUpdateActiveNotifications(const QVariantMap &receivedInformation);
    void processUpdateNotificationGroup(const QVariantMap &receivedInformation);
    void processUpdateNotification(const QVariantMap &receivedInformation);
    void processUpdateChatNotificationSettings(const QVariantMap &receivedInformation);
    void processUpdateMessageContent(const QVariantMap &receivedInformation);
    void processUpdateDeleteMessages(const QVariantMap &receivedInformation);
    void processChats(const QVariantMap &receivedInformation);
    void processChat(const QVariantMap &receivedInformation);
    void processUpdateRecentStickers(const QVariantMap &receivedInformation);
    void processStickers(const QVariantMap &receivedInformation);
    void processAnimations(const QVariantMap &receivedInformation);
    void processProxy(const QVariantMap &receivedInformation);
    void processProxies(const QVariantMap &receivedInformation);
    void processSeconds(const QVariantMap &receivedInformation);
    void processUpdateInstalledStickerSets(const QVariantMap &receivedInformation);
    void processStickerSets(const QVariantMap &receivedInformation);
    void processStickerSet(const QVariantMap &receivedInformation);
    void processChatMembers(const QVariantMap &receivedInformation);
    void processChatEvents(const QVariantMap &receivedInformation);
    void processChatJoinRequests(const QVariantMap &receivedInformation);
    void processUpdateChatPendingJoinRequests(const QVariantMap &receivedInformation);
    void processUpdateDefaultBackground(const QVariantMap &receivedInformation);
    void processUpdateChatBackground(const QVariantMap &receivedInformation);
    void processBackgrounds(const QVariantMap &receivedInformation);
    void processBackground(const QVariantMap &receivedInformation);
    void processUpdateNewChatJoinRequest(const QVariantMap &receivedInformation);
    void processUserFullInfo(const QVariantMap &receivedInformation);
    void processUpdateUserFullInfo(const QVariantMap &receivedInformation);
    void processBasicGroupFullInfo(const QVariantMap &receivedInformation);
    void processUpdateBasicGroupFullInfo(const QVariantMap &receivedInformation);
    void processSupergroupFullInfo(const QVariantMap &receivedInformation);
    void processUpdateSupergroupFullInfo(const QVariantMap &receivedInformation);
    void processUserProfilePhotos(const QVariantMap &receivedInformation);
    void processUpdateChatPermissions(const QVariantMap &receivedInformation);
    void processUpdateChatPhoto(const QVariantMap &receivedInformation);
    void processUpdateChatTitle(const QVariantMap &receivedInformation);
    void processUpdateChatPinnedMessage(const QVariantMap &receivedInformation);
    void processUpdateMessageIsPinned(const QVariantMap &receivedInformation);
    void processUsers(const QVariantMap &receivedInformation);
    void processMessageSenders(const QVariantMap &receivedInformation);
    void processPollVoters(const QVariantMap &receivedInformation);
    void processError(const QVariantMap &receivedInformation);
    void processSecretChat(const QVariantMap &receivedInformation);
    void processUpdateSecretChat(const QVariantMap &receivedInformation);
    void processUpdateMessageEdited(const QVariantMap &receivedInformation);
    void processImportedContacts(const QVariantMap &receivedInformation);
    void processUpdateChatIsMarkedAsUnread(const QVariantMap &receivedInformation);
    void processUpdateChatDraftMessage(const QVariantMap &receivedInformation);
    void processUpdateChatReplyMarkup(const QVariantMap &receivedInformation);
    void processInlineQueryResults(const QVariantMap &receivedInformation);
    void processCallbackQueryAnswer(const QVariantMap &receivedInformation);
    void processUserPrivacySettingRules(const QVariantMap &receivedInformation);
    void processUpdateUserPrivacySettingRules(const QVariantMap &receivedInformation);
    void processUpdateMessageInteractionInfo(const QVariantMap &receivedInformation);
    void processSessions(const QVariantMap &receivedInformation);
    void processAvailableReactions(const QVariantMap &receivedInformation);
    void processAddedReactions(const QVariantMap &receivedInformation);
    void processMessageViewers(const QVariantMap &receivedInformation);
    void processMessageThreadInfo(const QVariantMap &receivedInformation);
    void processUpdateChatUnreadMentionCount(const QVariantMap &receivedInformation);
    void processUpdateChatUnreadReactionCount(const QVariantMap &receivedInformation);
    void processUpdateMessageUnreadReactions(const QVariantMap &receivedInformation);
    void processUpdateActiveEmojiReactions(const QVariantMap &receivedInformation);
    void processForumTopics(const QVariantMap &receivedInformation);
    void processForumTopic(const QVariantMap &receivedInformation);
    void processForumTopicInfoCreated(const QVariantMap &receivedInformation);
    void processUpdateForumTopicInfo(const QVariantMap &receivedInformation);
    void processUpdateForumTopicUpdate(const QVariantMap &receivedInformation);
    void processUpdateChatFolders(const QVariantMap &receivedInformation);
    void processChatFolderInfo(const QVariantMap &receivedInformation);
    void processChatFolder(const QVariantMap &receivedInformation);
    void processUpdateChatThemes(const QVariantMap &receivedInformation);
    void processUpdateChatActiveStories(const QVariantMap &receivedInformation);
    void processUpdateActiveStoryList(const QVariantMap &receivedInformation);
    void processUpdateStoryListChatCount(const QVariantMap &receivedInformation);
    void processUpdateStory(const QVariantMap &receivedInformation);
    void processStory(const QVariantMap &receivedInformation);
    void processUpdateStoryDeleted(const QVariantMap &receivedInformation);
    void processStoriesList(const QVariantMap &receivedInformation);
    void processStoryInteractions(const QVariantMap &receivedInformation);
    void processFormattedText(const QVariantMap &receivedInformation);
    void processRichMessage(const QVariantMap &receivedInformation);
    void processUpdateChatIsTranslatable(const QVariantMap &receivedInformation);
    void processFixedText(const QVariantMap &receivedInformation);
    void processUpdateTextCompositionStyles(const QVariantMap &receivedInformation);
    void processTextCompositionStyle(const QVariantMap &receivedInformation);
    void processMessageProperties(const QVariantMap &receivedInformation);
    void processUpdateChatAction(const QVariantMap &receivedInformation);
};

#endif // TDLIBRECEIVER_H
