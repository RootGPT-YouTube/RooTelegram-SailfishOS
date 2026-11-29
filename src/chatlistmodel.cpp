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

#include "chatlistmodel.h"
#include "rootelegramutils.h"
#include <QListIterator>
#include <QDateTime>

#define DEBUG_MODULE ChatListModel
#include "debuglog.h"

namespace {
    const QString ID("id");
    const QString DATE("date");
    const QString TEXT("text");
    const QString TYPE("type");
    const QString TITLE("title");
    const QString PHOTO("photo");
    const QString SMALL("small");
    const QString ORDER("order");
    const QString CHAT_ID("chat_id");
    const QString CONTENT("content");
    const QString LAST_MESSAGE("last_message");
    const QString DRAFT_MESSAGE("draft_message");
    const QString SENDER_ID("sender_id");
    const QString USER_ID("user_id");
    const QString BASIC_GROUP_ID("basic_group_id");
    const QString SUPERGROUP_ID("supergroup_id");
    const QString UNREAD_COUNT("unread_count");
    const QString UNREAD_MENTION_COUNT("unread_mention_count");
    const QString UNREAD_REACTION_COUNT("unread_reaction_count");
    const QString AVAILABLE_REACTIONS("available_reactions");
    const QString NOTIFICATION_SETTINGS("notification_settings");
    const QString LAST_READ_INBOX_MESSAGE_ID("last_read_inbox_message_id");
    const QString LAST_READ_OUTBOX_MESSAGE_ID("last_read_outbox_message_id");
    const QString SENDING_STATE("sending_state");
    const QString IS_CHANNEL("is_channel");
    const QString IS_VERIFIED("is_verified");
    const QString IS_MARKED_AS_UNREAD("is_marked_as_unread");
    const QString IS_PINNED("is_pinned");
    const QString PINNED_MESSAGE_ID("pinned_message_id");
    const QString PENDING_JOIN_REQUESTS("pending_join_requests");
    const QString TOTAL_COUNT("total_count");
    const QString _TYPE("@type");
    const QString SECRET_CHAT_ID("secret_chat_id");
}

class ChatListModel::ChatData
{
public:

    ChatData(TDLibWrapper *tdLibWrapper, const QVariantMap &data);

    int compareTo(const ChatData *chat) const;
    bool setOrder(const QString &order);
    const QVariant lastMessage(const QString &key) const;
    QString title() const;
    int unreadCount() const;
    int unreadMentionCount() const;
    int unreadReactionCount() const;
    QVariant availableReactions() const;
    QVariant photoSmall() const;
    qlonglong lastReadInboxMessageId() const;
    qlonglong senderUserId() const;
    qlonglong senderChatId() const;
    bool senderIsChat() const;
    qlonglong senderMessageDate() const;
    QString senderMessageText() const;
    QString senderMessageStatus() const;
    qlonglong draftMessageDate() const;
    QString draftMessageText() const;
    bool isChannel() const;
    bool isGroup() const;
    bool isForum() const;
    bool isHidden() const;
    bool isMarkedAsUnread() const;
    bool isPinned() const;
    bool updateUnreadCount(int unreadCount);
    bool updateLastReadInboxMessageId(qlonglong messageId);
    QVector<int> updateLastMessage(const QVariantMap &message);
    QVector<int> updateGroup(const TDLibWrapper::Group *group);
    QVector<int> updateSecretChat(const QVariantMap &secretChatDetails);
    TDLibWrapper *tdLibWrapper;

public:
    QVariantMap chatData;
    qlonglong chatId;
    qlonglong order;
    qlonglong groupId;
    bool verified;
    TDLibWrapper::ChatType chatType;
    TDLibWrapper::ChatMemberStatus memberStatus;
    TDLibWrapper::SecretChatState secretChatState;

};

ChatListModel::ChatData::ChatData(TDLibWrapper *tdLibWrapper, const QVariantMap &data) :
    tdLibWrapper(tdLibWrapper),
    chatData(data),
    chatId(data.value(ID).toLongLong()),
    order(data.value(ORDER).toLongLong()),
    groupId(0),
    verified(false),
    memberStatus(TDLibWrapper::ChatMemberStatusUnknown),
    secretChatState(TDLibWrapper::SecretChatStateUnknown)
{
    const QVariantMap type(data.value(TYPE).toMap());
    switch (chatType = TDLibWrapper::chatTypeFromString(type.value(_TYPE).toString())) {
    case TDLibWrapper::ChatTypeBasicGroup:
        groupId = type.value(BASIC_GROUP_ID).toLongLong();
        break;
    case TDLibWrapper::ChatTypeSupergroup:
        groupId = type.value(SUPERGROUP_ID).toLongLong();
        break;
    case TDLibWrapper::ChatTypeUnknown:
    case TDLibWrapper::ChatTypePrivate:
    case TDLibWrapper::ChatTypeSecret:
        break;
    }
}

void ChatListModel::handleChatPendingJoinRequestsUpdated(qlonglong chatId, const QVariantMap &pendingJoinRequests)
{
    if (chatIndexMap.contains(chatId)) {
        LOG("Updating pending join requests for" << chatId << "count:" << pendingJoinRequests.value(TOTAL_COUNT).toInt());
        const int chatIndex = chatIndexMap.value(chatId);
        ChatData *chat = chatList.at(chatIndex);
        chat->chatData.insert(PENDING_JOIN_REQUESTS, pendingJoinRequests);
        QVector<int> changedRoles;
        changedRoles.append(ChatListModel::RoleDisplay);
        const QModelIndex modelIndex(index(chatIndex));
        emit dataChanged(modelIndex, modelIndex, changedRoles);
        emit chatChanged(chatId);
    } else {
        ChatData *chat = hiddenChats.value(chatId);
        if (chat) {
            LOG("Updating pending join requests for hidden chat" << chatId << "count:" << pendingJoinRequests.value(TOTAL_COUNT).toInt());
            chat->chatData.insert(PENDING_JOIN_REQUESTS, pendingJoinRequests);
            return;
        }
        chat = folderFilteredChats.value(chatId);
        if (chat) {
            LOG("Updating pending join requests for folder filtered chat" << chatId << "count:" << pendingJoinRequests.value(TOTAL_COUNT).toInt());
            chat->chatData.insert(PENDING_JOIN_REQUESTS, pendingJoinRequests);
        }
    }
}

int ChatListModel::ChatData::compareTo(const ChatData *other) const
{
    if (order == other->order) {
        return (chatId < other->chatId) ? 1 : -1;
    } else {
        // This puts most recent ones to the top of the list
        return (order < other->order) ? 1 : -1;
    }
}

bool ChatListModel::ChatData::setOrder(const QString &newOrder)
{
    if (!newOrder.isEmpty()) {
        chatData.insert(ORDER, newOrder);
        order = newOrder.toLongLong();
        return true;
    }
    return false;
}

inline const QVariant ChatListModel::ChatData::lastMessage(const QString &key) const
{
    return chatData.value(LAST_MESSAGE).toMap().value(key);
}

QString ChatListModel::ChatData::title() const
{
    return chatData.value(TITLE).toString();
}

int ChatListModel::ChatData::unreadCount() const
{
    return chatData.value(UNREAD_COUNT).toInt();
}

int ChatListModel::ChatData::unreadMentionCount() const
{
    return chatData.value(UNREAD_MENTION_COUNT).toInt();
}

QVariant ChatListModel::ChatData::availableReactions() const
{
    return chatData.value(AVAILABLE_REACTIONS);
}

int ChatListModel::ChatData::unreadReactionCount() const
{
    return chatData.value(UNREAD_REACTION_COUNT).toInt();
}

QVariant ChatListModel::ChatData::photoSmall() const
{
    return chatData.value(PHOTO).toMap().value(SMALL);
}

qlonglong ChatListModel::ChatData::lastReadInboxMessageId() const
{
    return chatData.value(LAST_READ_INBOX_MESSAGE_ID).toLongLong();
}

qlonglong ChatListModel::ChatData::senderUserId() const
{
    return lastMessage(SENDER_ID).toMap().value(USER_ID).toLongLong();
}

qlonglong ChatListModel::ChatData::senderChatId() const
{
    return lastMessage(SENDER_ID).toMap().value(CHAT_ID).toLongLong();
}

bool ChatListModel::ChatData::senderIsChat() const
{
    return lastMessage(SENDER_ID).toMap().value(_TYPE).toString() == "messageSenderChat";
}

qlonglong ChatListModel::ChatData::senderMessageDate() const
{
    return lastMessage(DATE).toLongLong();
}

QString ChatListModel::ChatData::senderMessageText() const
{
    qlonglong myUserId = tdLibWrapper->getUserInformation().value(ID).toLongLong();
    return RooTelegramUtils::getMessageShortText(tdLibWrapper, lastMessage(CONTENT).toMap(), isChannel(), myUserId, lastMessage(SENDER_ID).toMap() );
}


QString ChatListModel::ChatData::senderMessageStatus() const
{
    qlonglong myUserId = tdLibWrapper->getUserInformation().value(ID).toLongLong();
    if (isChannel() || myUserId != senderUserId() || myUserId == chatId) {
        return "";
    }
    // Pallini colorati di stato (#12): verde=letto, blu=consegnato,
    // arancione=in invio, rosso=non recapitato.
    if (lastMessage(ID) == chatData.value(LAST_READ_OUTBOX_MESSAGE_ID)) {
        return "&nbsp;&nbsp;<font color=\"#4caf50\">●</font>";
    } else {
        QVariantMap lastMessage = chatData.value(LAST_MESSAGE).toMap();
        if (lastMessage.contains(SENDING_STATE)) {
            QVariantMap sendingState = lastMessage.value(SENDING_STATE).toMap();
            if (sendingState.value(_TYPE).toString() == "messageSendingStatePending") {
                return "&nbsp;&nbsp;<font color=\"#ff9800\">●</font>";
            } else {
                return "&nbsp;&nbsp;<font color=\"#f44336\">●</font>";
            }
        } else {
            return "&nbsp;&nbsp;<font color=\"#2196f3\">●</font>";
        }
    }
}
qlonglong ChatListModel::ChatData::draftMessageDate() const
{
    QVariantMap draft = chatData.value(DRAFT_MESSAGE).toMap();
    if(draft.isEmpty()) {
        return qlonglong(0);
    }
    return draft.value(DATE).toLongLong();
}

QString ChatListModel::ChatData::draftMessageText() const
{
    QVariantMap draft = chatData.value(DRAFT_MESSAGE).toMap();
    if(draft.isEmpty()) {
        return QString();
    }
    // draftMessageContentText (TDLib 1.8.67); le bozze vocali/video non hanno testo.
    return draft.value(CONTENT).toMap().value(TEXT).toMap().value(TEXT).toString();
}

bool ChatListModel::ChatData::isChannel() const
{
    return chatData.value(TYPE).toMap().value(IS_CHANNEL).toBool();
}

// "Gruppo" per il filtro per tipo di Barbara: gruppi base, supergruppi e forum.
// I canali (supergruppi con is_channel) NO: hanno un filtro tutto loro.
bool ChatListModel::ChatData::isGroup() const
{
    return chatType == TDLibWrapper::ChatTypeBasicGroup
            || (chatType == TDLibWrapper::ChatTypeSupergroup && !isChannel());
}

bool ChatListModel::ChatData::isForum() const
{
    // is_forum vive sul SUPERGRUPPO, non sulla chat: va risolto dalla cache.
    if (chatType != TDLibWrapper::ChatTypeSupergroup) {
        return false;
    }
    const qlonglong groupId = chatData.value(TYPE).toMap().value(SUPERGROUP_ID).toLongLong();
    if (!groupId) {
        return false;
    }
    return tdLibWrapper->getSuperGroup(groupId).value("is_forum").toBool();
}

bool ChatListModel::ChatData::isHidden() const
{
    // Cover all enum values so that compiler warns us when/if enum gets extended
    switch (chatType) {
    case TDLibWrapper::ChatTypeBasicGroup:
    case TDLibWrapper::ChatTypeSupergroup:
        switch (memberStatus) {
        case TDLibWrapper::ChatMemberStatusLeft:
        case TDLibWrapper::ChatMemberStatusUnknown:
        case TDLibWrapper::ChatMemberStatusBanned:
            return true;
        case TDLibWrapper::ChatMemberStatusCreator:
        case TDLibWrapper::ChatMemberStatusAdministrator:
        case TDLibWrapper::ChatMemberStatusMember:
        case TDLibWrapper::ChatMemberStatusRestricted:
            if (chatData.value(LAST_MESSAGE).isNull()) {
                return true;
            }
            break;
        }
        break;
    case TDLibWrapper::ChatTypeUnknown:
        return true;
    case TDLibWrapper::ChatTypePrivate:
        if (chatData.value(LAST_MESSAGE).isNull()) {
            return true;
        }
        break;
    case TDLibWrapper::ChatTypeSecret:
        if (secretChatState == TDLibWrapper::SecretChatStateClosed) {
            return true;
        }
        break;
    }
    return false;
}

bool ChatListModel::ChatData::isMarkedAsUnread() const
{
    return chatData.value(IS_MARKED_AS_UNREAD).toBool();
}

bool ChatListModel::ChatData::isPinned() const
{
    return chatData.value(IS_PINNED).toBool();
}

bool ChatListModel::ChatData::updateUnreadCount(int count)
{
    const int prevUnreadCount(unreadCount());
    chatData.insert(UNREAD_COUNT, count);
    return prevUnreadCount != unreadCount();
}

bool ChatListModel::ChatData::updateLastReadInboxMessageId(qlonglong messageId)
{
    const qlonglong prevLastReadInboxMessageId(lastReadInboxMessageId());
    chatData.insert(LAST_READ_INBOX_MESSAGE_ID, messageId);
    return prevLastReadInboxMessageId != lastReadInboxMessageId();
}

QVector<int> ChatListModel::ChatData::updateLastMessage(const QVariantMap &message)
{
    const qlonglong prevSenderUserId(senderUserId());
    const qlonglong prevSenderMessageDate(senderMessageDate());
    const QString prevSenderMessageText(senderMessageText());
    const QString prevSenderMessageStatus(senderMessageStatus());


    chatData.insert(LAST_MESSAGE, message);

    QVector<int> changedRoles;
    changedRoles.append(RoleDisplay);
    if (prevSenderUserId != senderUserId()) {
        changedRoles.append(RoleLastMessageSenderId);
    }
    if (prevSenderMessageDate != senderMessageDate()) {
        changedRoles.append(RoleLastMessageDate);
    }
    if (prevSenderMessageText != senderMessageText()) {
        changedRoles.append(RoleFilter);
        changedRoles.append(RoleLastMessageText);
    }
    if (prevSenderMessageStatus != senderMessageStatus()) {
        changedRoles.append(RoleLastMessageStatus);
    }
    return changedRoles;
}

QVector<int> ChatListModel::ChatData::updateGroup(const TDLibWrapper::Group *group)
{
    QVector<int> changedRoles;

    if (group && groupId == group->groupId) {
        const TDLibWrapper::ChatMemberStatus groupMemberStatus = group->chatMemberStatus();
        if (memberStatus != groupMemberStatus) {
            memberStatus = groupMemberStatus;
            changedRoles.append(RoleChatMemberStatus);
        }
        // There's no "is_verified" in "basic_group" but that's ok since
        // it naturally becomes false
        const bool groupIsVerified = group->groupInfo.value(IS_VERIFIED).toBool();
        if (verified != groupIsVerified) {
            verified = groupIsVerified;
            changedRoles.append(RoleIsVerified);
        }
    }
    return changedRoles;
}

QVector<int> ChatListModel::ChatData::updateSecretChat(const QVariantMap &secretChatDetails)
{
    QVector<int> changedRoles;

    TDLibWrapper::SecretChatState newSecretChatState = TDLibWrapper::secretChatStateFromString(secretChatDetails.value("state").toMap().value(_TYPE).toString());
    if (newSecretChatState != secretChatState) {
        secretChatState = newSecretChatState;
        changedRoles.append(RoleSecretChatState);
    }
    return changedRoles;
}

ChatListModel::ChatListModel(TDLibWrapper *tdLibWrapper, AppSettings *appSettings) : showHiddenChats(false), activeFolderId(0)
{
    this->tdLibWrapper = tdLibWrapper;
    this->appSettings = appSettings;
    connect(tdLibWrapper, SIGNAL(newChatDiscovered(QString, QVariantMap)), this, SLOT(handleChatDiscovered(QString, QVariantMap)));
    connect(tdLibWrapper, SIGNAL(chatLastMessageUpdated(QString, QString, QVariantMap)), this, SLOT(handleChatLastMessageUpdated(QString, QString, QVariantMap)));
    connect(tdLibWrapper, SIGNAL(chatOrderUpdated(QString, QString)), this, SLOT(handleChatOrderUpdated(QString, QString)));
    connect(tdLibWrapper, SIGNAL(chatFolderPositionUpdated(QString, int, QString, bool)), this, SLOT(handleChatFolderPositionUpdated(QString, int, QString, bool)));
    connect(tdLibWrapper, SIGNAL(chatReadInboxUpdated(QString, QString, int)), this, SLOT(handleChatReadInboxUpdated(QString, QString, int)));
    connect(tdLibWrapper, SIGNAL(forumTopicsReceived(qlonglong, QVariantList, int, qlonglong, qlonglong, qlonglong)), this, SLOT(handleForumTopicsReceived(qlonglong, QVariantList, int, qlonglong, qlonglong, qlonglong)));
    connect(tdLibWrapper, SIGNAL(chatOpened(qlonglong)), this, SLOT(handleChatOpened(qlonglong)));
    connect(tdLibWrapper, SIGNAL(chatReadOutboxUpdated(QString, QString)), this, SLOT(handleChatReadOutboxUpdated(QString, QString)));
    connect(tdLibWrapper, SIGNAL(chatPhotoUpdated(qlonglong, QVariantMap)), this, SLOT(handleChatPhotoUpdated(qlonglong, QVariantMap)));
    connect(tdLibWrapper, SIGNAL(chatPinnedMessageUpdated(qlonglong, qlonglong)), this, SLOT(handleChatPinnedMessageUpdated(qlonglong, qlonglong)));
    connect(tdLibWrapper, SIGNAL(messageSendSucceeded(qlonglong, qlonglong, QVariantMap)), this, SLOT(handleMessageSendSucceeded(qlonglong, qlonglong, QVariantMap)));
    connect(tdLibWrapper, SIGNAL(chatNotificationSettingsUpdated(QString, QVariantMap)), this, SLOT(handleChatNotificationSettingsUpdated(QString, QVariantMap)));
    connect(tdLibWrapper, SIGNAL(superGroupUpdated(qlonglong)), this, SLOT(handleGroupUpdated(qlonglong)));
    connect(tdLibWrapper, SIGNAL(basicGroupUpdated(qlonglong)), this, SLOT(handleGroupUpdated(qlonglong)));
    connect(tdLibWrapper, SIGNAL(secretChatUpdated(qlonglong, QVariantMap)), this, SLOT(handleSecretChatUpdated(qlonglong, QVariantMap)));
    connect(tdLibWrapper, SIGNAL(secretChatReceived(qlonglong, QVariantMap)), this, SLOT(handleSecretChatUpdated(qlonglong, QVariantMap)));
    connect(tdLibWrapper, SIGNAL(chatTitleUpdated(QString, QString)), this, SLOT(handleChatTitleUpdated(QString, QString)));
    connect(tdLibWrapper, SIGNAL(chatIsMarkedAsUnreadUpdated(qlonglong, bool)), this, SLOT(handleChatIsMarkedAsUnreadUpdated(qlonglong, bool)));
    connect(tdLibWrapper, SIGNAL(chatIsTranslatableUpdated(qlonglong, bool)), this, SLOT(handleChatIsTranslatableUpdated(qlonglong, bool)));
    connect(tdLibWrapper, SIGNAL(chatPinnedUpdated(qlonglong, bool)), this, SLOT(handleChatPinnedUpdated(qlonglong, bool)));
    connect(tdLibWrapper, SIGNAL(chatDraftMessageUpdated(qlonglong, QVariantMap, QString)), this, SLOT(handleChatDraftMessageUpdated(qlonglong, QVariantMap, QString)));
    connect(tdLibWrapper, SIGNAL(chatUnreadMentionCountUpdated(qlonglong, int)), this, SLOT(handleChatUnreadMentionCountUpdated(qlonglong, int)));
    connect(tdLibWrapper, SIGNAL(chatUnreadReactionCountUpdated(qlonglong, int)), this, SLOT(handleChatUnreadReactionCountUpdated(qlonglong, int)));
    connect(tdLibWrapper, SIGNAL(chatAvailableReactionsUpdated(qlonglong,QVariantMap)), this, SLOT(handleChatAvailableReactionsUpdated(qlonglong,QVariantMap)));
    connect(tdLibWrapper, SIGNAL(chatPendingJoinRequestsUpdated(qlonglong, QVariantMap)), this, SLOT(handleChatPendingJoinRequestsUpdated(qlonglong, QVariantMap)));
    // Whenever TDLib aggregates an unread state update for any chat list, re-emit
    // privateUnreadStateChanged so the cover can refresh its private-only counts.
    connect(tdLibWrapper, SIGNAL(unreadMessageCountUpdated(QVariantMap)), this, SIGNAL(privateUnreadStateChanged()));
    connect(tdLibWrapper, SIGNAL(unreadChatCountUpdated(QVariantMap)), this, SIGNAL(privateUnreadStateChanged()));

    // Don't start the timer until we have at least one chat
    relativeTimeRefreshTimer = new QTimer(this);
    relativeTimeRefreshTimer->setSingleShot(false);
    relativeTimeRefreshTimer->setInterval(30000);
    connect(relativeTimeRefreshTimer, SIGNAL(timeout()), SLOT(handleRelativeTimeRefreshTimer()));
    connect(this, SIGNAL(rowsInserted(QModelIndex,int,int)), SIGNAL(countChanged()));
    connect(this, SIGNAL(rowsRemoved(QModelIndex,int,int)), SIGNAL(countChanged()));
    connect(this, SIGNAL(modelReset()), SIGNAL(countChanged()));
}

ChatListModel::~ChatListModel()
{
    LOG("Destroying myself...");
    qDeleteAll(chatList);
    qDeleteAll(hiddenChats.values());
    qDeleteAll(folderFilteredChats.values());
}

void ChatListModel::reset()
{
    chatList.clear();
    hiddenChats.clear();
    folderFilteredChats.clear();
    folderOrders.clear();
    activeFolderId = 0;
}

QHash<int,QByteArray> ChatListModel::roleNames() const
{
    QHash<int,QByteArray> roles;
    roles.insert(ChatListModel::RoleDisplay, "display");
    roles.insert(ChatListModel::RoleChatId, "chat_id");
    roles.insert(ChatListModel::RoleChatType, "chat_type");
    roles.insert(ChatListModel::RoleGroupId, "group_id");
    roles.insert(ChatListModel::RoleTitle, "title");
    roles.insert(ChatListModel::RolePhotoSmall, "photo_small");
    roles.insert(ChatListModel::RoleUnreadCount, "unread_count");
    roles.insert(ChatListModel::RoleUnreadMentionCount, "unread_mention_count");
    roles.insert(ChatListModel::RoleUnreadReactionCount, "unread_reaction_count");
    roles.insert(ChatListModel::RoleAvailableReactions, "available_reactions");
    roles.insert(ChatListModel::RoleLastReadInboxMessageId, "last_read_inbox_message_id");
    roles.insert(ChatListModel::RoleLastMessageSenderId, "last_message_sender_id");
    roles.insert(ChatListModel::RoleLastMessageDate, "last_message_date");
    roles.insert(ChatListModel::RoleLastMessageText, "last_message_text");
    roles.insert(ChatListModel::RoleLastMessageStatus, "last_message_status");
    roles.insert(ChatListModel::RoleChatMemberStatus, "chat_member_status");
    roles.insert(ChatListModel::RoleSecretChatState, "secret_chat_state");
    roles.insert(ChatListModel::RoleIsVerified, "is_verified");
    roles.insert(ChatListModel::RoleIsChannel, "is_channel");
    roles.insert(ChatListModel::RoleIsGroup, "is_group");
    roles.insert(ChatListModel::RoleIsMarkedAsUnread, "is_marked_as_unread");
    roles.insert(ChatListModel::RoleIsPinned, "is_pinned");
    roles.insert(ChatListModel::RoleFilter, "filter");
    roles.insert(ChatListModel::RoleDraftMessageDate, "draft_message_date");
    roles.insert(ChatListModel::RoleDraftMessageText, "draft_message_text");
    return roles;
}

int ChatListModel::rowCount(const QModelIndex &) const
{
    return chatList.size();
}

QVariant ChatListModel::data(const QModelIndex &index, int role) const
{
    const int row = index.row();
    if (row >= 0 && row < chatList.size()) {
        const ChatData *data = chatList.at(row);
        switch ((ChatListModel::Role)role) {
        case ChatListModel::RoleDisplay: return data->chatData;
        case ChatListModel::RoleChatId: return data->chatId;
        case ChatListModel::RoleChatType: return data->chatType;
        case ChatListModel::RoleGroupId: return data->groupId;
        case ChatListModel::RoleTitle: return data->title();
        case ChatListModel::RolePhotoSmall: return data->photoSmall();
        case ChatListModel::RoleUnreadCount: return data->unreadCount();
        case ChatListModel::RoleUnreadMentionCount: return data->unreadMentionCount();
        case ChatListModel::RoleAvailableReactions: return data->availableReactions();
        case ChatListModel::RoleUnreadReactionCount: return data->unreadReactionCount();
        case ChatListModel::RoleLastReadInboxMessageId: return data->lastReadInboxMessageId();
        case ChatListModel::RoleLastMessageSenderId: return data->senderUserId();
        case ChatListModel::RoleLastMessageText: return data->senderMessageText();
        case ChatListModel::RoleLastMessageDate: return data->senderMessageDate();
        case ChatListModel::RoleLastMessageStatus: return data->senderMessageStatus();
        case ChatListModel::RoleChatMemberStatus: return data->memberStatus;
        case ChatListModel::RoleSecretChatState: return data->secretChatState;
        case ChatListModel::RoleIsVerified: return data->verified;
        case ChatListModel::RoleIsChannel: return data->isChannel();
        case ChatListModel::RoleIsGroup: return data->isGroup();
        case ChatListModel::RoleIsMarkedAsUnread: return data->isMarkedAsUnread();
        case ChatListModel::RoleIsPinned: return data->isPinned();
        case ChatListModel::RoleFilter: return data->title() + " " + data->senderMessageText();
        case ChatListModel::RoleDraftMessageText: return data->draftMessageText();
        case ChatListModel::RoleDraftMessageDate: return data->draftMessageDate();
        }
    }
    return QVariant();
}

void ChatListModel::redrawModel()
{
    LOG("Enforcing UI redraw...");
    layoutChanged();
}

QVariantMap ChatListModel::get(int row)
{

    QHash<int,QByteArray> names = roleNames();
    QHashIterator<int, QByteArray> i(names);
    QVariantMap res;
    QModelIndex idx = index(row, 0);
    while (i.hasNext()) {
        i.next();
        QVariant data = idx.data(i.key());
        res[i.value()] = data;
    }
    return res;
}

QVariantMap ChatListModel::getById(qlonglong chatId)
{
    if (chatIndexMap.contains(chatId)) {
        return chatList.value(chatIndexMap.value(chatId))->chatData;
    }
    // Chat filtrata fuori dalla cartella attiva (es. apertura da notifica
    // mentre l'utente è in una cartella che non contiene quella chat)
    if (folderFilteredChats.contains(chatId)) {
        return folderFilteredChats.value(chatId)->chatData;
    }
    if (hiddenChats.contains(chatId)) {
        return hiddenChats.value(chatId)->chatData;
    }
    return QVariantMap();
}

int ChatListModel::updateChatOrder(int chatIndex)
{
    ChatData *chat = chatList.at(chatIndex);

    const int n = chatList.size();
    int newIndex = chatIndex;
    while (newIndex > 0 && chat->compareTo(chatList.at(newIndex-1)) < 0) {
        newIndex--;
    }
    if (newIndex == chatIndex) {
        while (newIndex < n-1 && chat->compareTo(chatList.at(newIndex+1)) > 0) {
            newIndex++;
        }
    }
    if (newIndex != chatIndex) {
        LOG("Moving chat" << chat->chatId << "from position" << chatIndex << "to" << newIndex);
        beginMoveRows(QModelIndex(), chatIndex, chatIndex, QModelIndex(), (newIndex < chatIndex) ? newIndex : (newIndex+1));
        chatList.move(chatIndex, newIndex);
        chatIndexMap.insert(chat->chatId, newIndex);
        // Update damaged part of the map
        const int last = qMax(chatIndex, newIndex);
        if (newIndex < chatIndex) {
            // First index is already correct
            for (int i = newIndex + 1; i <= last; i++) {
                chatIndexMap.insert(chatList.at(i)->chatId, i);
            }
        } else {
            // Last index is already correct
            for (int i = chatIndex; i < last; i++) {
                chatIndexMap.insert(chatList.at(i)->chatId, i);
            }
        }
        endMoveRows();
    } else {
        LOG("Chat" << chat->chatId << "stays at position" << chatIndex);
    }

    return newIndex;
}

void ChatListModel::enableRefreshTimer()
{
    // Start timestamp refresh timer if not yet active (usually when the first visible chat is discovered)
    if (!relativeTimeRefreshTimer->isActive()) {
        LOG("Enabling refresh timer");
        relativeTimeRefreshTimer->start();
    }
}

int ChatListModel::getTotalUnreadCount() const
{
    int unreadMessages = 0;
    for (const ChatData *chat : chatList) {
        unreadMessages += qMax(0, chat->unreadCount());
    }
    // Anche le chat non visibili nella vista corrente: con una cartella o un
    // filtro per tipo attivo le altre stanno qui, e il totale in testata deve
    // restare il totale.
    for (const ChatData *chat : hiddenChats.values()) {
        unreadMessages += qMax(0, chat->unreadCount());
    }
    for (const ChatData *chat : folderFilteredChats.values()) {
        unreadMessages += qMax(0, chat->unreadCount());
    }
    return unreadMessages;
}

QVariantMap ChatListModel::getFolderUnreadCounts() const
{
    QVariantMap counts;
    QList<const ChatData*> allChats;
    for (const ChatData *chat : chatList) {
        allChats.append(chat);
    }
    for (const ChatData *chat : hiddenChats.values()) {
        allChats.append(chat);
    }
    for (const ChatData *chat : folderFilteredChats.values()) {
        allChats.append(chat);
    }

    for (const ChatData *chat : allChats) {
        const int unread = chat->unreadCount();
        if (unread <= 0) {
            continue;
        }
        if (!folderOrders.contains(chat->chatId)) {
            continue;
        }
        const QHash<int, QString> &orders = folderOrders.value(chat->chatId);
        for (auto it = orders.constBegin(); it != orders.constEnd(); ++it) {
            // 0 non e' una cartella ("Tutte"); un ordine vuoto o "0" significa
            // "non in questa cartella".
            if (it.key() == 0 || it.value().isEmpty() || it.value() == QStringLiteral("0")) {
                continue;
            }
            const QString key(QString::number(it.key()));
            counts.insert(key, counts.value(key, 0).toInt() + unread);
        }
    }
    return counts;
}

void ChatListModel::calculateUnreadState()
{
    if (this->appSettings->onlineOnlyMode()) {
        LOG("Online-only mode: Calculating unread state on my own...");
        int unreadMessages = 0;
        int unreadChats = 0;
        QListIterator<ChatData*> chatIterator(this->chatList);
        while (chatIterator.hasNext()) {
            ChatData *currentChat = chatIterator.next();
            int unreadCount = currentChat->unreadCount();
            if (unreadCount > 0) {
                unreadChats++;
                unreadMessages += unreadCount;
            }
        }
        LOG("Online-only mode: New unread state:" << unreadMessages << unreadChats);
        emit unreadStateChanged(unreadMessages, unreadChats);
    }
    emit privateUnreadStateChanged();
}

QVariantMap ChatListModel::getPrivateUnreadCounts() const
{
    int unreadMessages = 0;
    int unreadChats = 0;
    QListIterator<ChatData*> chatIterator(this->chatList);
    while (chatIterator.hasNext()) {
        ChatData *currentChat = chatIterator.next();
        if (currentChat->chatType != TDLibWrapper::ChatTypePrivate
                && currentChat->chatType != TDLibWrapper::ChatTypeSecret) {
            continue;
        }
        const int unreadCount = currentChat->unreadCount();
        if (unreadCount > 0) {
            unreadChats++;
            unreadMessages += unreadCount;
        }
    }
    QVariantMap result;
    result.insert("unread_messages", unreadMessages);
    result.insert("unread_chats", unreadChats);
    return result;
}

QVariantList ChatListModel::getAllChatIds() const
{
    QVariantList ids;
    QListIterator<ChatData*> chatIterator(this->chatList);
    while (chatIterator.hasNext()) {
        ids.append(QVariant(chatIterator.next()->chatId));
    }
    QHashIterator<qlonglong, ChatData*> hiddenIterator(this->hiddenChats);
    while (hiddenIterator.hasNext()) {
        hiddenIterator.next();
        ids.append(QVariant(hiddenIterator.key()));
    }
    return ids;
}

QString ChatListModel::getChatTitle(qlonglong chatId) const
{
    if (chatIndexMap.contains(chatId)) {
        return chatList.at(chatIndexMap.value(chatId))->title();
    }
    if (hiddenChats.contains(chatId)) {
        return hiddenChats.value(chatId)->title();
    }
    return QString();
}

void ChatListModel::addVisibleChat(ChatData *chat)
{
    // Badge dei forum: il conteggio chat-level non e' quello giusto, e la somma
    // dei topic finora si calcolava SOLO aprendo la pagina dei topic (per questo
    // il badge non combaciava finche' non si entrava nel gruppo). Qui la
    // chiediamo appena la chat compare, ma solo se ha davvero dei non letti:
    // sui forum gia' letti non ha senso spendere un round-trip.
    // ⛔⛔ La condizione `unreadCount() > 0` era SBAGLIATA proprio qui: su un forum il
    // conteggio chat-level e' ESATTAMENTE quello inaffidabile che ci ha costretti a
    // sommare i topic (vedi setForumUnreadCount e il commento a :1026). Spesso vale 0
    // mentre i topic hanno messaggi da leggere ⇒ il refresh non partiva e il badge
    // nasceva solo aprendo la pagina dei topic, che se lo calcola per conto suo
    // (ForumTopicsPage.qml:582) — da cui «non compare finche' non entro ed esco».
    // ⭐ Misurato dall'utente il 2026-09-15: DUE gruppi forum, comportamento DIVERSO e
    // stabile fra riavvii — «Libreitalia gamers» col badge subito, «Raspberry Pi Italia»
    // senza. Una differenza per gruppo, non globale: e' il filtro, non un guasto.
    // Il costo e' un getForumTopics per forum all'avvio, gia' limitato dal throttle di
    // 5 s per chat dentro requestForumUnreadRefresh().
    if (chat && chat->isForum()) {
        qWarning() << "[FORUMBADGE] inserimento chat" << chat->chatId
                   << "| unread chat-level" << chat->unreadCount()
                   << "| forum true -> chiedo il refresh";
        requestForumUnreadRefresh(chat->chatId);
    }
    const int n = chatList.size();
    int pos;
    for (pos = 0; pos < n && chat->compareTo(chatList.at(pos)) >= 0; pos++);
    LOG("Adding chat" << chat->chatId << "at" << pos);
    beginInsertRows(QModelIndex(), pos, pos);
    chatList.insert(pos, chat);
    chatIndexMap.insert(chat->chatId, pos);
    // Update damaged part of the map
    for (int i = pos + 1; i <= n; i++) {
        chatIndexMap.insert(chatList.at(i)->chatId, i);
    }
    endInsertRows();
    if (this->tdLibWrapper->getJoinChatRequested()) {
        this->tdLibWrapper->registerJoinChat();
        emit chatJoined(chat->chatId, chat->chatData.value("title").toString());
    }
    enableRefreshTimer();
}

void ChatListModel::updateChatVisibility(const TDLibWrapper::Group *group)
{
    LOG("Updating chat visibility" << (group ? qPrintable(QString::number(group->groupId)) : ""));
    // See if any group has been removed from from view
    for (int i = 0; i < chatList.size(); i++) {
        ChatData *chat = chatList.at(i);
        const QVector<int> changedRoles(chat->updateGroup(group));
        if (chat->isHidden() && !showHiddenChats) {
            LOG("Hiding chat" << chat->chatId << "at" << i);
            beginRemoveRows(QModelIndex(), i, i);
            chatList.removeAt(i);
            // Update damaged part of the map
            const int n = chatList.size();
            for (int pos = i; pos < n; pos++) {
                chatIndexMap.insert(chatList.at(pos)->chatId, pos);
            }
            i--;
            hiddenChats.insert(chat->chatId, chat);
            endRemoveRows();
        } else if (!changedRoles.isEmpty()) {
            const QModelIndex modelIndex(index(i));
            emit dataChanged(modelIndex, modelIndex, changedRoles);
        }
    }

    // And see if any group been added to the view
    const QList<ChatData*> hiddenChatList = hiddenChats.values();
    const int n = hiddenChatList.size();
    for (int j = 0; j < n; j++) {
        ChatData *chat = hiddenChatList.at(j);
        chat->updateGroup(group);
        if (!chat->isHidden() || showHiddenChats) {
            hiddenChats.remove(chat->chatId);
            addVisibleChat(chat);
        }
    }
}

void ChatListModel::updateSecretChatVisibility(const QVariantMap secretChatDetails)
{
    LOG("Updating secret chat visibility" << secretChatDetails.value(ID).toString());
    // See if any secret chat has been closed
    for (int i = 0; i < chatList.size(); i++) {
        ChatData *chat = chatList.at(i);
        if (chat->chatType != TDLibWrapper::ChatTypeSecret) {
            continue;
        }
        if (chat->chatData.value(TYPE).toMap().value(SECRET_CHAT_ID).toLongLong() != secretChatDetails.value(ID).toLongLong()) {
            continue;
        }
        const QVector<int> changedRoles(chat->updateSecretChat(secretChatDetails));
        if (chat->isHidden() && !showHiddenChats) {
            LOG("Hiding chat" << chat->chatId << "at" << i);
            beginRemoveRows(QModelIndex(), i, i);
            chatList.removeAt(i);
            // Update damaged part of the map
            const int n = chatList.size();
            for (int pos = i; pos < n; pos++) {
                chatIndexMap.insert(chatList.at(pos)->chatId, pos);
            }
            i--;
            hiddenChats.insert(chat->chatId, chat);
            endRemoveRows();
        } else if (!changedRoles.isEmpty()) {
            const QModelIndex modelIndex(index(i));
            emit dataChanged(modelIndex, modelIndex, changedRoles);
        }
    }
}

bool ChatListModel::showAllChats() const
{
    return showHiddenChats;
}

void ChatListModel::setShowAllChats(bool showAll)
{
    if (showHiddenChats != showAll) {
        showHiddenChats = showAll;
        updateChatVisibility(Q_NULLPTR);
        emit showAllChatsChanged();
    }
}

// Costruisce un ChatData completo (ordini cartelle, gruppo, secret chat) a
// partire dal payload di updateNewChat. Condiviso tra il ramo "chat nuova" e
// il ramo "chat già nota" (rimpiazzo in place dopo il riciclo del client TDLib).
ChatListModel::ChatData *ChatListModel::buildChatData(const QVariantMap &chatToBeAdded)
{
    ChatData *chat = new ChatData(tdLibWrapper, chatToBeAdded);

    // Salva l'ordine principale in folderOrders[chatId][0] per poter ripristinare "Tutte"
    const QString initialOrder = chatToBeAdded.value(ORDER).toString();
    if (!initialOrder.isEmpty()) {
        folderOrders[chat->chatId][0] = initialOrder;
    }

    // Leggi il campo "positions" per pre-popolare le posizioni nelle cartelle.
    // Questo è CRITICO: senza questo, i folderOrders per le cartelle vengono popolati
    // solo da eventi updateChatPosition asincroni che arrivano DOPO che l'utente
    // ha già selezionato una cartella, causando una lista vuota/sbagliata.
    const QVariantList positions = chatToBeAdded.value("positions").toList();
    for (const QVariant &posVar : positions) {
        const QVariantMap posMap = posVar.toMap();
        const QVariantMap listMap = posMap.value("list").toMap();
        const QString listType = listMap.value("@type").toString();
        if (listType == "chatListFolder") {
            const int folderId = listMap.value("chat_folder_id").toInt();
            const QString folderOrder = posMap.value("order").toString();
            if (folderId > 0 && !folderOrder.isEmpty()) {
                folderOrders[chat->chatId][folderId] = folderOrder;
                LOG("Pre-populated folder order for chat" << chat->chatId << "folder" << folderId << "order" << folderOrder);
            }
        }
    }

    const TDLibWrapper::Group *group = tdLibWrapper->getGroup(chat->groupId);
    if (group) {
        chat->updateGroup(group);
    }

    if (chat->chatType == TDLibWrapper::ChatTypeSecret) {
        QVariantMap secretChatDetails = tdLibWrapper->getSecretChatFromCache(chatToBeAdded.value(TYPE).toMap().value(SECRET_CHAT_ID).toLongLong());
        if (!secretChatDetails.isEmpty()) {
            chat->updateSecretChat(secretChatDetails);
        }
    }

    return chat;
}

void ChatListModel::handleChatDiscovered(const QString &, const QVariantMap &chatToBeAdded)
{
    const qlonglong knownChatId = chatToBeAdded.value(ID).toLongLong();
    const bool wasVisible = chatIndexMap.contains(knownChatId);
    if (wasVisible || hiddenChats.contains(knownChatId)) {
        // Dopo il riciclo del client TDLib (anti-RAM, TDLibWrapper::checkMemoryRecycle)
        // updateNewChat arriva di nuovo per OGNI chat della lista: senza questo ramo
        // ogni chat già nel modello verrebbe duplicata. Rimpiazza i dati in place,
        // gestendo anche l'eventuale cambio di visibilità.
        LOG("Known chat rediscovered" << knownChatId);
        ChatData *fresh = buildChatData(chatToBeAdded);
        if (wasVisible) {
            int chatIndex = chatIndexMap.value(knownChatId);
            delete chatList.at(chatIndex);
            chatList.replace(chatIndex, fresh);
            if (fresh->isHidden() && !showHiddenChats) {
                beginRemoveRows(QModelIndex(), chatIndex, chatIndex);
                chatList.removeAt(chatIndex);
                chatIndexMap.remove(knownChatId);
                const int n = chatList.size();
                for (int pos = chatIndex; pos < n; pos++) {
                    chatIndexMap.insert(chatList.at(pos)->chatId, pos);
                }
                hiddenChats.insert(knownChatId, fresh);
                endRemoveRows();
            } else {
                chatIndex = updateChatOrder(chatIndex);
                const QModelIndex modelIndex(index(chatIndex));
                emit dataChanged(modelIndex, modelIndex);
                emit chatChanged(knownChatId);
            }
        } else {
            delete hiddenChats.take(knownChatId);
            if (fresh->isHidden() && !showHiddenChats) {
                hiddenChats.insert(knownChatId, fresh);
            } else {
                addVisibleChat(fresh);
            }
        }
        return;
    }

    LOG("New chat discovered");
    ChatData *chat = buildChatData(chatToBeAdded);

    if (chat->isHidden() && !showHiddenChats) {
        LOG("Hidden chat" << chat->chatId);
        hiddenChats.insert(chat->chatId, chat);
    } else {
        LOG("Visible chat" << chat->chatId);
        addVisibleChat(chat);
    }
}

void ChatListModel::handleChatLastMessageUpdated(const QString &id, const QString &order, const QVariantMap &lastMessage)
{
    // Filtro scheduled: il last_message della chat list NON deve mostrare
    // un messaggio in coda di schedulazione (es. Saved Messages mostra
    // "Tu: Prova" prima dell'orario previsto).
    if (!lastMessage.value("scheduling_state").toMap().isEmpty()) {
        return;
    }
    const qlonglong msgDate = lastMessage.value("date").toLongLong();
    const qlonglong now = QDateTime::currentMSecsSinceEpoch() / 1000;
    if (msgDate > now + 60) {
        return;
    }
    bool ok;
    const qlonglong chatId = id.toLongLong(&ok);
    if (ok) {
        if (chatIndexMap.contains(chatId)) {
            int chatIndex = chatIndexMap.value(chatId);
            LOG("Updating last message for chat" << chatId <<" at index" << chatIndex << "new order" << order);
            ChatData *chat = chatList.at(chatIndex);
            if (chat->setOrder(order)) {
                chatIndex = updateChatOrder(chatIndex);
            }
            const QModelIndex modelIndex(index(chatIndex));
            emit dataChanged(modelIndex, modelIndex, chat->updateLastMessage(lastMessage));
            emit chatChanged(chatId);
        } else {
            ChatData *chat = hiddenChats.value(chatId);
            if (chat) {
                LOG("Updating last message for hidden chat" << chatId << "new order" << order);
                chat->setOrder(order);
                chat->chatData.insert(LAST_MESSAGE, lastMessage);
                // A chat can become visible (e.g. when a known contact joins Telegram)
                // When the private chat is discovered it doesn't have any messages, now it could be there...
                if (!chat->isHidden() || showHiddenChats) {
                    hiddenChats.remove(chatId);
                    addVisibleChat(chat);
                }
            }
        }
    }
}

void ChatListModel::handleChatOrderUpdated(const QString &id, const QString &order)
{
    bool ok;
    const qlonglong chatId = id.toLongLong(&ok);
    if (ok) {
        if (chatIndexMap.contains(chatId)) {
            LOG("Updating chat order of" << chatId << "to" << order);
            // Aggiorna SEMPRE l'ordine principale (anche quando siamo in una cartella)
            // altrimenti quando torniamo a "Tutte" usiamo un ordine stale
            if (!order.isEmpty()) {
                folderOrders[chatId][0] = order;
            }
            int chatIndex = chatIndexMap.value(chatId);
            if (chatList.at(chatIndex)->setOrder(order)) {
                updateChatOrder(chatIndex);
            }
        } else {
            ChatData *chat = hiddenChats.value(chatId);
            if (chat) {
                LOG("Updating order of hidden chat" << chatId << "to" << order);
                chat->setOrder(order);
            } else if (folderFilteredChats.contains(chatId)) {
                // Chat filtrata per cartella: aggiorna solo folderOrders[0], non la posizione visiva
                if (!order.isEmpty()) {
                    folderOrders[chatId][0] = order;
                }
            }
        }
    }
}

void ChatListModel::handleChatReadInboxUpdated(const QString &id, const QString &lastReadInboxMessageId, int unreadCount)
{
    bool ok;
    const qlonglong chatId = id.toLongLong(&ok);
    if (ok) {
        const qlonglong messageId = lastReadInboxMessageId.toLongLong();
        if (chatIndexMap.contains(chatId)) {
            LOG("Updating chat unread count for" << chatId << "unread messages" << unreadCount << ", last read message ID: " << lastReadInboxMessageId);
            const int chatIndex = chatIndexMap.value(chatId);
            ChatData *chat = chatList.at(chatIndex);
            QVector<int> changedRoles;
            changedRoles.append(ChatListModel::RoleDisplay);
            // d1: per i FORUM il conteggio chat-level di TDLib e' inaffidabile
            // (misurato sul campo: 600 a fronte di 867 non letti in un solo topic).
            // Il badge di un forum e' la SOMMA degli unread dei topic, scritta da
            // setForumUnreadCount(). Senza questa guardia i due valori si
            // sovrascrivevano a vicenda e il badge "ballava" a seconda di chi
            // scriveva per ultimo. Qui il chat-level diventa solo un TRIGGER per
            // ricalcolare la somma.
            if (chat->isForum()) {
                requestForumUnreadRefresh(chatId);
            } else if (chat->updateUnreadCount(unreadCount)) {
                changedRoles.append(ChatListModel::RoleUnreadCount);
            }
            if (chat->updateLastReadInboxMessageId(messageId)) {
                changedRoles.append(ChatListModel::RoleLastReadInboxMessageId);
            }
            const QModelIndex modelIndex(index(chatIndex));
            emit dataChanged(modelIndex, modelIndex, changedRoles);
            this->calculateUnreadState();
        } else {
            ChatData *chat = hiddenChats.value(chatId);
            if (chat) {
                LOG("Updating unread count for hidden chat" << chatId << "unread messages" << unreadCount << ", last read message ID: " << lastReadInboxMessageId);
                chat->updateUnreadCount(unreadCount);
                chat->updateLastReadInboxMessageId(messageId);
            }
        }
    }
}

void ChatListModel::handleChatOpened(qlonglong chatId)
{
    // Comportamento all'apertura di una chat (segnale chatOpened, vale per OGNI
    // apertura interna). Distinguiamo per TIPO:
    //  - PRIVATE/SECRET: azzeriamo SEMPRE e SUBITO il badge (aprirle = sei in fondo
    //    alla conversazione). Doppia mossa: read OTTIMISTICO nel modello (badge via
    //    istante) + read FORZATO sul server fino all'ultimo messaggio (non ritorna
    //    dopo sync/riavvio; TDLib conferma con updateChatReadInbox(0)).
    //  - CANALI/GRUPPI (incl. forum): NON forziamo il read fino all'ultimo messaggio
    //    ne' azzeriamo il badge in modo ottimistico. Il "letto" deve riflettere SOLO
    //    cio' che e' stato effettivamente SCROLLATO (gestito da ChatPage via
    //    handleScrollPositionChanged -> viewMessage force=false). Prima si marcava
    //    tutto letto all'apertura a prescindere dallo scroll (bug: aprendo un canale
    //    con N post non letti li azzerava tutti).
    // L'apertura ESTERNA/da notifica ha il suo force_read separato in
    // OverviewPage.markChatReadOnExternalOpen, quindi il deep-link resta corretto.
    // Cerchiamo la chat in tutti e tre i contenitori (visibile / fuori-cartella /
    // nascosta), non solo in chatIndexMap.
    ChatData *chat = nullptr;
    int chatIndex = -1;
    if (chatIndexMap.contains(chatId)) {
        chatIndex = chatIndexMap.value(chatId);
        chat = chatList.at(chatIndex);
    } else if (folderFilteredChats.contains(chatId)) {
        chat = folderFilteredChats.value(chatId);
    } else if (hiddenChats.contains(chatId)) {
        chat = hiddenChats.value(chatId);
    }
    if (!chat) {
        return;
    }

    // Solo PRIVATE/SECRET: marca tutto letto all'apertura. Canali e gruppi no
    // (letto solo cio' che si scrolla). Stessa condizione gia' usata altrove nel file.
    const bool markAllReadOnOpen =
            chat->chatType == TDLibWrapper::ChatTypePrivate ||
            chat->chatType == TDLibWrapper::ChatTypeSecret;

    const qlonglong lastMsgId = chat->lastMessage(ID).toLongLong();
    if (markAllReadOnOpen && lastMsgId != 0) {
        tdLibWrapper->viewMessage(chatId, lastMsgId, true);
    }
    if (chat->unreadMentionCount() > 0) {
        tdLibWrapper->readAllChatMentions(chatId);
    }
    if (chat->unreadReactionCount() > 0) {
        tdLibWrapper->readAllChatReactions(chatId);
    }

    QVector<int> changedRoles;
    // Azzeramento ottimistico del badge non letti SOLO per private/secret. Per
    // canali/gruppi il badge resta quello reale (scalato dallo scroll e da
    // updateChatReadInbox di TDLib), altrimenti mostrerebbe 0 con messaggi non letti.
    if (markAllReadOnOpen && chat->updateUnreadCount(0)) {
        changedRoles.append(ChatListModel::RoleUnreadCount);
    }
    if (chat->chatData.value(UNREAD_MENTION_COUNT).toInt() != 0) {
        chat->chatData.insert(UNREAD_MENTION_COUNT, 0);
        changedRoles.append(ChatListModel::RoleUnreadMentionCount);
    }
    if (chat->chatData.value(UNREAD_REACTION_COUNT).toInt() != 0) {
        chat->chatData.insert(UNREAD_REACTION_COUNT, 0);
        changedRoles.append(ChatListModel::RoleUnreadReactionCount);
    }
    if (!changedRoles.isEmpty()) {
        changedRoles.append(ChatListModel::RoleDisplay);
        if (chatIndex >= 0) {
            const QModelIndex modelIndex(index(chatIndex));
            emit dataChanged(modelIndex, modelIndex, changedRoles);
        }
        this->calculateUnreadState();
    }
}

void ChatListModel::markChatReadOptimistically(qlonglong chatId)
{
    // Clear ottimistico del badge (count + mentions + reactions) senza attendere
    // updateChatReadInbox di TDLib. Usato dall'apertura ESTERNA/da notifica: il
    // force-read sul server lo fa viewMessage(force=true) a parte. Necessario per
    // canali/gruppi, dove handleChatOpened non azzera piu' il badge all'apertura.
    // Cerca la chat nei tre contenitori (visibile / fuori-cartella / nascosta).
    ChatData *chat = nullptr;
    int chatIndex = -1;
    if (chatIndexMap.contains(chatId)) {
        chatIndex = chatIndexMap.value(chatId);
        chat = chatList.at(chatIndex);
    } else if (folderFilteredChats.contains(chatId)) {
        chat = folderFilteredChats.value(chatId);
    } else if (hiddenChats.contains(chatId)) {
        chat = hiddenChats.value(chatId);
    }
    if (!chat) {
        return;
    }

    QVector<int> changedRoles;
    if (chat->updateUnreadCount(0)) {
        changedRoles.append(ChatListModel::RoleUnreadCount);
    }
    if (chat->chatData.value(UNREAD_MENTION_COUNT).toInt() != 0) {
        chat->chatData.insert(UNREAD_MENTION_COUNT, 0);
        changedRoles.append(ChatListModel::RoleUnreadMentionCount);
    }
    if (chat->chatData.value(UNREAD_REACTION_COUNT).toInt() != 0) {
        chat->chatData.insert(UNREAD_REACTION_COUNT, 0);
        changedRoles.append(ChatListModel::RoleUnreadReactionCount);
    }
    if (!changedRoles.isEmpty()) {
        changedRoles.append(ChatListModel::RoleDisplay);
        if (chatIndex >= 0) {
            const QModelIndex modelIndex(index(chatIndex));
            emit dataChanged(modelIndex, modelIndex, changedRoles);
        }
        this->calculateUnreadState();
    }
}

void ChatListModel::requestForumUnreadRefresh(qlonglong chatId)
{
    // Throttle: updateChatReadInbox puo' arrivare in raffica, e ogni richiesta e'
    // un round-trip a TDLib. Al massimo una ogni 5 secondi per chat.
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    const qint64 last = forumUnreadRefreshedAt.value(chatId, 0);
    if (last != 0 && (now - last) < 5000) {
        return;
    }
    forumUnreadRefreshedAt.insert(chatId, now);
    // limit 50: nessuna paginazione (i gruppi in uso hanno meno di 50 topic).
    // ⚠️ Con piu' di 50 topic la somma resterebbe incompleta: vedi task 2.9.1 #7.
    tdLibWrapper->getForumTopics(chatId);
}

void ChatListModel::handleForumTopicsReceived(qlonglong chatId, const QVariantList &topics, int totalCount, qlonglong, qlonglong, qlonglong)
{
    Q_UNUSED(totalCount)
    if (!chatId) {
        return;
    }
    // Somma degli unread dei topic: e' il badge corretto per un forum.
    int unread = 0;
    int mentions = 0;
    for (const QVariant &entry : topics) {
        const QVariantMap topic = entry.toMap();
        unread += topic.value("unread_count").toInt();
        mentions += topic.value("unread_mention_count").toInt();
    }
    LOG("Forum badge for chat" << chatId << "= sum of" << topics.size() << "topics:" << unread << "unread," << mentions << "mentions");
    setForumUnreadCount(chatId, unread, mentions);
}

void ChatListModel::setForumUnreadCount(qlonglong chatId, int unreadCount, int unreadMentionCount)
{
    // d1: badge home di un forum = somma unread dei topic (vedi ForumTopicsPage).
    // Cerca la chat nei tre contenitori.
    ChatData *chat = nullptr;
    int chatIndex = -1;
    if (chatIndexMap.contains(chatId)) {
        chatIndex = chatIndexMap.value(chatId);
        chat = chatList.at(chatIndex);
    } else if (folderFilteredChats.contains(chatId)) {
        chat = folderFilteredChats.value(chatId);
    } else if (hiddenChats.contains(chatId)) {
        chat = hiddenChats.value(chatId);
    }
    if (!chat) {
        return;
    }

    QVector<int> changedRoles;
    if (chat->updateUnreadCount(unreadCount < 0 ? 0 : unreadCount)) {
        changedRoles.append(ChatListModel::RoleUnreadCount);
    }
    const int mentions = unreadMentionCount < 0 ? 0 : unreadMentionCount;
    if (chat->chatData.value(UNREAD_MENTION_COUNT).toInt() != mentions) {
        chat->chatData.insert(UNREAD_MENTION_COUNT, mentions);
        changedRoles.append(ChatListModel::RoleUnreadMentionCount);
    }
    if (!changedRoles.isEmpty()) {
        changedRoles.append(ChatListModel::RoleDisplay);
        if (chatIndex >= 0) {
            const QModelIndex modelIndex(index(chatIndex));
            emit dataChanged(modelIndex, modelIndex, changedRoles);
        }
        this->calculateUnreadState();
    }
}

void ChatListModel::handleChatReadOutboxUpdated(const QString &id, const QString &lastReadOutboxMessageId)
{
    bool ok;
    const qlonglong chatId = id.toLongLong(&ok);
    if (ok) {
        if (chatIndexMap.contains(chatId)) {
            LOG("Updating last read message for" << chatId << "last ID" << lastReadOutboxMessageId);
            const int chatIndex = chatIndexMap.value(chatId);
            ChatData *chat = chatList.at(chatIndex);
            chat->chatData.insert(LAST_READ_OUTBOX_MESSAGE_ID, lastReadOutboxMessageId);
            const QModelIndex modelIndex(index(chatIndex));
            emit dataChanged(modelIndex, modelIndex);
        } else {
            ChatData *chat = hiddenChats.value(chatId);
            if (chat) {
                chat->chatData.insert(LAST_READ_OUTBOX_MESSAGE_ID, lastReadOutboxMessageId);
            }
        }
    }
}

void ChatListModel::handleChatPhotoUpdated(qlonglong chatId, const QVariantMap &photo)
{
    if (chatIndexMap.contains(chatId)) {
        LOG("Updating chat photo for" << chatId);
        const int chatIndex = chatIndexMap.value(chatId);
        ChatData *chat = chatList.at(chatIndex);
        chat->chatData.insert(PHOTO, photo);
        QVector<int> changedRoles;
        changedRoles.append(ChatListModel::RolePhotoSmall);
        const QModelIndex modelIndex(index(chatIndex));
        emit dataChanged(modelIndex, modelIndex, changedRoles);
    } else {
        ChatData *chat = hiddenChats.value(chatId);
        if (chat) {
            LOG("Updating photo for hidden chat" << chatId);
            chat->chatData.insert(PHOTO, photo);
        }
    }
}

void ChatListModel::handleChatPinnedMessageUpdated(qlonglong chatId, qlonglong pinnedMessageId)
{
    if (chatIndexMap.contains(chatId)) {
        LOG("Updating pinned message for" << chatId);
        const int chatIndex = chatIndexMap.value(chatId);
        ChatData *chat = chatList.at(chatIndex);
        chat->chatData.insert(PINNED_MESSAGE_ID, pinnedMessageId);
    } else {
        ChatData *chat = hiddenChats.value(chatId);
        if (chat) {
            LOG("Updating pinned message for hidden chat" << chatId);
            chat->chatData.insert(PINNED_MESSAGE_ID, pinnedMessageId);
        }
    }
}

void ChatListModel::handleMessageSendSucceeded(qlonglong messageId, qlonglong oldMessageId, const QVariantMap &message)
{
    // Filtro scheduled: dopo invio scheduled, TDLib emette messageSendSucceeded
    // con il messaggio ancora marcato scheduling_state. Non deve aggiornare il
    // last_message della chat list (causa "Tu: Prova" nella preview).
    if (!message.value("scheduling_state").toMap().isEmpty()) {
        return;
    }
    const qlonglong msgDate = message.value("date").toLongLong();
    const qlonglong now = QDateTime::currentMSecsSinceEpoch() / 1000;
    if (msgDate > now + 60) {
        return;
    }
    bool ok;
    const qlonglong chatId(message.value(CHAT_ID).toLongLong(&ok));
    if (ok) {
        if (chatIndexMap.contains(chatId)) {
            const int chatIndex = chatIndexMap.value(chatId);
            LOG("Updating last message for chat" << chatId << "at index" << chatIndex << ", as message was sent, old ID:" << oldMessageId << ", new ID:" << messageId);
            const QModelIndex modelIndex(index(chatIndex));
            emit dataChanged(modelIndex, modelIndex, chatList.at(chatIndex)->updateLastMessage(message));
        } else {
            ChatData *chat = hiddenChats.value(chatId);
            if (chat) {
                LOG("Updating last message for hidden chat" << chatId << ", as message was sent, old ID:" << oldMessageId << ", new ID:" << messageId);
                chat->chatData.insert(LAST_MESSAGE, message);
            }
        }
    }
}

void ChatListModel::handleChatNotificationSettingsUpdated(const QString &id, const QVariantMap &chatNotificationSettings)
{
    bool ok;
    const qlonglong chatId = id.toLongLong(&ok);
    if (ok) {
        if (chatIndexMap.contains(chatId)) {
            const int chatIndex = chatIndexMap.value(chatId);
            LOG("Updating notification settings for chat" << chatId << "at index" << chatIndex);
            ChatData *chat = chatList.at(chatIndex);
            chat->chatData.insert(NOTIFICATION_SETTINGS, chatNotificationSettings);
            const QModelIndex modelIndex(index(chatIndex));
            emit dataChanged(modelIndex, modelIndex);
        } else {
            ChatData *chat = hiddenChats.value(chatId);
            if (chat) {
                chat->chatData.insert(NOTIFICATION_SETTINGS, chatNotificationSettings);
            }
        }
    }
}

void ChatListModel::handleGroupUpdated(qlonglong groupId)
{
    updateChatVisibility(tdLibWrapper->getGroup(groupId));

    // ⚠️ Secondo buco, indipendente dal primo: `ChatData::isForum()` (:303) risponde
    // leggendo la CACHE dei supergruppi. All'inserimento della chat quella cache puo'
    // essere ancora vuota ⇒ isForum() dice `false` ⇒ niente refresh, e il badge del
    // forum non nasce comunque. Qui l'informazione e' appena arrivata: se la chat e'
    // un forum, ricalcoliamo adesso. Il throttle di requestForumUnreadRefresh() evita
    // le raffiche, quindi ripassare di qui piu' volte non costa round-trip.
    for (int i = 0; i < chatList.size(); i++) {
        ChatData *chat = chatList.at(i);
        if (!chat) {
            continue;
        }
        const qlonglong chatGroupId = chat->chatData.value(TYPE).toMap().value(SUPERGROUP_ID).toLongLong();
        if (chatGroupId == groupId && chat->isForum()) {
            qWarning() << "[FORUMBADGE] info supergruppo arrivata per la chat" << chat->chatId
                       << "| unread chat-level" << chat->unreadCount()
                       << "-> chiedo il refresh";
            requestForumUnreadRefresh(chat->chatId);
        }
    }
}

void ChatListModel::handleSecretChatUpdated(qlonglong secretChatId, const QVariantMap &secretChat)
{
    LOG("Updating visibility of secret chat " << secretChatId);
    updateSecretChatVisibility(secretChat);
}

void ChatListModel::handleChatTitleUpdated(const QString &chatId, const QString &title)
{
    qlonglong chatIdLongLong = chatId.toLongLong();
    if (chatIndexMap.contains(chatIdLongLong)) {
        LOG("Updating title for" << chatId);
        const int chatIndex = chatIndexMap.value(chatIdLongLong);
        ChatData *chat = chatList.at(chatIndex);
        chat->chatData.insert(TITLE, title);
        QVector<int> changedRoles;
        changedRoles.append(ChatListModel::RoleTitle);
        changedRoles.append(ChatListModel::RoleFilter);
        const QModelIndex modelIndex(index(chatIndex));
        emit dataChanged(modelIndex, modelIndex, changedRoles);
    } else {
        ChatData *chat = hiddenChats.value(chatId.toLongLong());
        if (chat) {
            LOG("Updating title for hidden chat" << chatId);
            chat->chatData.insert(TITLE, title);
        }
    }
}

void ChatListModel::handleChatPinnedUpdated(qlonglong chatId, bool chatIsPinned)
{
    if (chatIndexMap.contains(chatId)) {
        LOG("Updating chat is pinned for" << chatId << chatIsPinned);
        const int chatIndex = chatIndexMap.value(chatId);
        ChatData *chat = chatList.at(chatIndex);
        chat->chatData.insert(IS_PINNED, chatIsPinned);
        QVector<int> changedRoles;
        changedRoles.append(ChatListModel::RoleIsPinned);
        const QModelIndex modelIndex(index(chatIndex));
        emit dataChanged(modelIndex, modelIndex, changedRoles);
    } else {
        ChatData *chat = hiddenChats.value(chatId);
        if (chat) {
            LOG("Updating chat is pinned for hidden chat" << chatId);
            chat->chatData.insert(IS_PINNED, chatIsPinned);
        }
    }
}

// 4.1 #2: tiene aggiornato is_translatable nei dati della chat, da cui ChatPage legge
// chatInformation quando la si apre (senza, una barra nascosta ricompariva riaprendo).
void ChatListModel::handleChatIsTranslatableUpdated(qlonglong chatId, bool isTranslatable)
{
    ChatData *chat = chatIndexMap.contains(chatId) ? chatList.at(chatIndexMap.value(chatId)) : hiddenChats.value(chatId);
    if (chat) {
        chat->chatData.insert("is_translatable", isTranslatable);
    }
}

void ChatListModel::handleChatIsMarkedAsUnreadUpdated(qlonglong chatId, bool chatIsMarkedAsUnread)
{
    if (chatIndexMap.contains(chatId)) {
        LOG("Updating chat is marked as unread for" << chatId << chatIsMarkedAsUnread);
        const int chatIndex = chatIndexMap.value(chatId);
        ChatData *chat = chatList.at(chatIndex);
        chat->chatData.insert(IS_MARKED_AS_UNREAD, chatIsMarkedAsUnread);
        QVector<int> changedRoles;
        changedRoles.append(ChatListModel::RoleIsMarkedAsUnread);
        const QModelIndex modelIndex(index(chatIndex));
        emit dataChanged(modelIndex, modelIndex, changedRoles);
    } else {
        ChatData *chat = hiddenChats.value(chatId);
        if (chat) {
            LOG("Updating chat is marked as unread for hidden chat" << chatId);
            chat->chatData.insert(IS_MARKED_AS_UNREAD, chatIsMarkedAsUnread);
        }
    }
}

void ChatListModel::handleChatDraftMessageUpdated(qlonglong chatId, const QVariantMap &draftMessage, const QString &order)
{
    LOG("Updating draft message for" << chatId);
    if (chatIndexMap.contains(chatId)) {
        const int chatIndex = chatIndexMap.value(chatId);
        ChatData *chat = chatList.at(chatIndex);
        chat->chatData.insert(DRAFT_MESSAGE, draftMessage);

        QVector<int> changedRoles;
        changedRoles.append(ChatListModel::RoleDraftMessageDate);
        changedRoles.append(ChatListModel::RoleDraftMessageText);
        const QModelIndex modelIndex(index(chatIndex));
        emit dataChanged(modelIndex, modelIndex, changedRoles);
        if (chat->setOrder(order)) {
            updateChatOrder(chatIndex);
        }
    }
}

void ChatListModel::handleChatUnreadMentionCountUpdated(qlonglong chatId, int unreadMentionCount)
{
    if (chatIndexMap.contains(chatId)) {
        LOG("Updating mention count for" << chatId << unreadMentionCount);
        const int chatIndex = chatIndexMap.value(chatId);
        ChatData *chat = chatList.at(chatIndex);
        chat->chatData.insert(UNREAD_MENTION_COUNT, unreadMentionCount);
        QVector<int> changedRoles;
        changedRoles.append(ChatListModel::RoleUnreadMentionCount);
        const QModelIndex modelIndex(index(chatIndex));
        emit dataChanged(modelIndex, modelIndex, changedRoles);
    } else {
        ChatData *chat = hiddenChats.value(chatId);
        if (chat) {
            LOG("Updating mention count for hidden chat" << chatId << unreadMentionCount);
            chat->chatData.insert(UNREAD_MENTION_COUNT, unreadMentionCount);
        }
    }
}

void ChatListModel::handleChatUnreadReactionCountUpdated(qlonglong chatId, int unreadReactionCount)
{
    if (chatIndexMap.contains(chatId)) {
        LOG("Updating reaction count for" << chatId << unreadReactionCount);
        const int chatIndex = chatIndexMap.value(chatId);
        ChatData *chat = chatList.at(chatIndex);
        chat->chatData.insert(UNREAD_REACTION_COUNT, unreadReactionCount);
        QVector<int> changedRoles;
        changedRoles.append(ChatListModel::RoleUnreadReactionCount);
        const QModelIndex modelIndex(index(chatIndex));
        emit dataChanged(modelIndex, modelIndex, changedRoles);
    } else {
        ChatData *chat = hiddenChats.value(chatId);
        if (chat) {
            LOG("Updating reaction count for hidden chat" << chatId << unreadReactionCount);
            chat->chatData.insert(UNREAD_REACTION_COUNT, unreadReactionCount);
        }
    }
}

void ChatListModel::handleChatAvailableReactionsUpdated(qlonglong chatId, const QVariantMap availableReactions)
{
    if (chatIndexMap.contains(chatId)) {
        LOG("Updating available reaction type for" << chatId << availableReactions);
        const int chatIndex = chatIndexMap.value(chatId);
        ChatData *chat = chatList.at(chatIndex);
        chat->chatData.insert(AVAILABLE_REACTIONS, availableReactions);
        QVector<int> changedRoles;
        changedRoles.append(ChatListModel::RoleAvailableReactions);
        const QModelIndex modelIndex(index(chatIndex));
        emit dataChanged(modelIndex, modelIndex, changedRoles);
    } else {
        ChatData *chat = hiddenChats.value(chatId);
        if (chat) {
            LOG("Updating available reaction type for hidden chat" << chatId << availableReactions);
            chat->chatData.insert(AVAILABLE_REACTIONS, availableReactions);
        }
    }
}

void ChatListModel::handleRelativeTimeRefreshTimer()
{
    LOG("Refreshing timestamps");
    QVector<int> roles;
    roles.append(ChatListModel::RoleLastMessageDate);
    roles.append(ChatListModel::RoleLastMessageStatus);
    emit dataChanged(index(0), index(chatList.size() - 1), roles);
}

void ChatListModel::handleChatFolderPositionUpdated(const QString &chatId, int folderId, const QString &order, bool isPinned)
{
    bool ok;
    const qlonglong id = chatId.toLongLong(&ok);
    if (!ok) return;

    // Salva l'ordine della cartella per questa chat
    folderOrders[id][folderId] = order;

    if (activeFolderId == folderId) {
        // Questa chat appartiene alla cartella attiva con un ordine valido?
        const bool hasValidOrder = !order.isEmpty() && order != QStringLiteral("0");

        if (hasValidOrder) {
            // Se la chat era filtrata fuori, ora va rimessa in lista
            if (folderFilteredChats.contains(id)) {
                ChatData *chat = folderFilteredChats.take(id);
                chat->setOrder(order);
                if (!chat->isHidden() || showHiddenChats) {
                    addVisibleChat(chat);
                }
            } else if (chatIndexMap.contains(id)) {
                // È già in lista: aggiorna ordine e posizione
                LOG("Updating folder position for chat" << id << "folder" << folderId << "order" << order);
                int chatIndex = chatIndexMap.value(id);
                if (chatList.at(chatIndex)->setOrder(order)) {
                    updateChatOrder(chatIndex);
                }
                if (chatList.at(chatIndexMap.value(id))->chatData.value("is_pinned").toBool() != isPinned) {
                    ChatData *chat = chatList.at(chatIndexMap.value(id));
                    chat->chatData.insert("is_pinned", isPinned);
                    const int idx = chatIndexMap.value(id);
                    emit dataChanged(index(idx), index(idx));
                }
            }
        } else {
            // Ordine zero/vuoto = chat rimossa dalla cartella: filtrala
            if (chatIndexMap.contains(id)) {
                int chatIndex = chatIndexMap.value(id);
                ChatData *chat = chatList.at(chatIndex);
                beginRemoveRows(QModelIndex(), chatIndex, chatIndex);
                chatList.removeAt(chatIndex);
                const int n = chatList.size();
                for (int pos = chatIndex; pos < n; pos++) {
                    chatIndexMap.insert(chatList.at(pos)->chatId, pos);
                }
                chatIndexMap.remove(id);
                folderFilteredChats.insert(id, chat);
                endRemoveRows();
                emit countChanged();
            }
        }
    } else if (activeFolderId == 0 && folderId == 0) {
        // Aggiornamento posizione nella lista principale
        if (chatIndexMap.contains(id)) {
            int chatIndex = chatIndexMap.value(id);
            LOG("Updating main position for chat" << id << "order" << order);
            if (chatList.at(chatIndex)->setOrder(order)) {
                updateChatOrder(chatIndex);
            }
        }
    }
}

void ChatListModel::setActiveFolder(int folderId)
{
    if (activeFolderId == folderId) return;
    activeFolderId = folderId;

    // ── Passo 1: ripristina sempre le chat filtrate dalla cartella precedente ──
    // Rimettiamo in chatList tutte le chat in folderFilteredChats
    if (!folderFilteredChats.isEmpty()) {
        const QList<ChatData*> toRestore = folderFilteredChats.values();
        folderFilteredChats.clear();
        for (ChatData *chat : toRestore) {
            // Ripristina l'ordine principale (folder 0)
            if (folderOrders.contains(chat->chatId) && folderOrders[chat->chatId].contains(0)) {
                chat->setOrder(folderOrders[chat->chatId][0]);
            }
            // Aggiunge di nuovo alla lista visibile (se non è già hidden per altri motivi)
            if (!chat->isHidden() || showHiddenChats) {
                addVisibleChat(chat);
            } else {
                hiddenChats.insert(chat->chatId, chat);
            }
        }
    }

    if (folderId == 0) {
        // ── "Tutte": già ripristinato sopra, riordina e fine ──
        LOG("Switching to main chat list");
        // Aggiorna gli ordini principali e riordina
        beginResetModel();
        for (ChatData *chat : chatList) {
            if (folderOrders.contains(chat->chatId) && folderOrders[chat->chatId].contains(0)) {
                chat->setOrder(folderOrders[chat->chatId][0]);
            }
        }
        std::sort(chatList.begin(), chatList.end(), [](const ChatData *a, const ChatData *b) {
            return a->compareTo(b) < 0;
        });
        chatIndexMap.clear();
        for (int i = 0; i < chatList.size(); i++) {
            chatIndexMap.insert(chatList.at(i)->chatId, i);
        }
        endResetModel();
        emit countChanged();
        return;
    }

    // ── Passo 2: switch a cartella specifica ─────────────────────────
    // Strategia robusta per primo accesso e accessi successivi:
    // 1. Sposta TUTTE le chat in folderFilteredChats (lista pulita)
    // 2. Re-aggiungi subito quelle con posizione già nota per questa cartella
    // 3. Le restanti arrivano via handleChatFolderPositionUpdated man mano
    //    che TDLib invia gli updateChatPosition — funziona al primo E successivi accessi
    LOG("Switching to folder" << folderId);

    beginResetModel();

    // Sposta tutto in folderFilteredChats
    for (ChatData *chat : chatList) {
        folderFilteredChats.insert(chat->chatId, chat);
    }
    chatList.clear();
    chatIndexMap.clear();

    // Re-aggiungi immediatamente le chat con posizione nota per questa cartella
    QList<qlonglong> toReAdd;
    for (auto it = folderFilteredChats.begin(); it != folderFilteredChats.end(); ++it) {
        const qlonglong cid = it.key();
        if (folderOrders.contains(cid)
                && folderOrders[cid].contains(folderId)
                && !folderOrders[cid][folderId].isEmpty()
                && folderOrders[cid][folderId] != QStringLiteral("0")) {
            toReAdd.append(cid);
        }
    }
    for (const qlonglong cid : toReAdd) {
        ChatData *chat = folderFilteredChats.take(cid);
        chat->setOrder(folderOrders[cid][folderId]);
        chatList.append(chat);
    }

    // Ordina le chat re-aggiunte
    std::sort(chatList.begin(), chatList.end(), [](const ChatData *a, const ChatData *b) {
        return a->compareTo(b) < 0;
    });
    for (int i = 0; i < chatList.size(); i++) {
        chatIndexMap.insert(chatList.at(i)->chatId, i);
    }

    endResetModel();
    emit countChanged();
    LOG("Folder" << folderId << ": showing" << chatList.size()
        << "known chats, waiting for" << folderFilteredChats.size() << "position updates");
}
