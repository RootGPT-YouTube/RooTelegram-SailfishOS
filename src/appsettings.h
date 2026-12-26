/*
    Forked in 2026 by RootGPT

    This file is part of RooTelegram, a fork of the Fernschreiber project
    (https://github.com/Wunderfitz/harbour-fernschreiber), which is
    licensed under the GNU General Public License v3.0. The original
    license is available at:
    https://github.com/Wunderfitz/harbour-fernschreiber/blob/master/LICENSE
*/

#ifndef APPSETTINGS_H
#define APPSETTINGS_H

#include <QObject>
#include <QSettings>
#include <QStandardPaths>
#include <QStringList>

class AppSettings : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool sendByEnter READ getSendByEnter WRITE setSendByEnter NOTIFY sendByEnterChanged)
    Q_PROPERTY(bool focusTextAreaAfterSend READ getFocusTextAreaAfterSend WRITE setFocusTextAreaAfterSend NOTIFY focusTextAreaAfterSendChanged)
    Q_PROPERTY(bool useOpenWith READ getUseOpenWith WRITE setUseOpenWith NOTIFY useOpenWithChanged)
    Q_PROPERTY(bool showStickersAsEmojis READ showStickersAsEmojis WRITE setShowStickersAsEmojis NOTIFY showStickersAsEmojisChanged)
    Q_PROPERTY(bool showStickersAsImages READ showStickersAsImages WRITE setShowStickersAsImages NOTIFY showStickersAsImagesChanged)
    Q_PROPERTY(bool animateStickers READ animateStickers WRITE setAnimateStickers NOTIFY animateStickersChanged)
    Q_PROPERTY(bool notificationTurnsDisplayOn READ notificationTurnsDisplayOn WRITE setNotificationTurnsDisplayOn NOTIFY notificationTurnsDisplayOnChanged)
    Q_PROPERTY(bool notificationSoundsEnabled READ notificationSoundsEnabled WRITE setNotificationSoundsEnabled NOTIFY notificationSoundsEnabledChanged)
    Q_PROPERTY(bool notificationSuppressContent READ notificationSuppressContent WRITE setNotificationSuppressContent NOTIFY notificationSuppressContentChanged)
    Q_PROPERTY(NotificationFeedback notificationFeedback READ notificationFeedback WRITE setNotificationFeedback NOTIFY notificationFeedbackChanged)
    Q_PROPERTY(bool notificationAlwaysShowPreview READ notificationAlwaysShowPreview WRITE setNotificationAlwaysShowPreview NOTIFY notificationAlwaysShowPreviewChanged)
    Q_PROPERTY(bool goToQuotedMessage READ goToQuotedMessage WRITE setGoToQuotedMessage NOTIFY goToQuotedMessageChanged)
    Q_PROPERTY(bool storageOptimizer READ storageOptimizer WRITE setStorageOptimizer NOTIFY storageOptimizerChanged)
    Q_PROPERTY(bool allowInlineBotLocationAccess READ allowInlineBotLocationAccess WRITE setAllowInlineBotLocationAccess NOTIFY allowInlineBotLocationAccessChanged)
    Q_PROPERTY(int remainingInteractionHints READ remainingInteractionHints WRITE setRemainingInteractionHints NOTIFY remainingInteractionHintsChanged)
    Q_PROPERTY(int remainingDoubleTapHints READ remainingDoubleTapHints WRITE setRemainingDoubleTapHints NOTIFY remainingDoubleTapHintsChanged)
    Q_PROPERTY(bool onlineOnlyMode READ onlineOnlyMode WRITE setOnlineOnlyMode NOTIFY onlineOnlyModeChanged)
    Q_PROPERTY(bool delayMessageRead READ delayMessageRead WRITE setDelayMessageRead NOTIFY delayMessageReadChanged)
    Q_PROPERTY(bool notificationsEnabled READ notificationsEnabled WRITE setNotificationsEnabled NOTIFY notificationsEnabledChanged)
    Q_PROPERTY(bool notificationStoriesEnabled READ notificationStoriesEnabled WRITE setNotificationStoriesEnabled NOTIFY notificationStoriesEnabledChanged)
    Q_PROPERTY(bool notificationReactionsEnabled READ notificationReactionsEnabled WRITE setNotificationReactionsEnabled NOTIFY notificationReactionsEnabledChanged)
    // Alias deprecato: il daemon ora è sempre attivo. Il vecchio toggle
    // controlla soltanto la pubblicazione delle notifiche desktop.
    Q_PROPERTY(bool daemonEnabled READ notificationsEnabled WRITE setNotificationsEnabled NOTIFY notificationsEnabledChanged)
    Q_PROPERTY(bool focusTextAreaOnChatOpen READ getFocusTextAreaOnChatOpen WRITE setFocusTextAreaOnChatOpen NOTIFY focusTextAreaOnChatOpenChanged)
    Q_PROPERTY(SponsoredMess sponsoredMess READ getSponsoredMess WRITE setSponsoredMess NOTIFY sponsoredMessChanged)
    Q_PROPERTY(bool highlightUnreadConversations READ highlightUnreadConversations WRITE setHighlightUnreadConversations NOTIFY highlightUnreadConversationsChanged)
    Q_PROPERTY(bool coverHideGroupChannelUnread READ coverHideGroupChannelUnread WRITE setCoverHideGroupChannelUnread NOTIFY coverHideGroupChannelUnreadChanged)
    Q_PROPERTY(bool disableVideoPreload READ disableVideoPreload WRITE setDisableVideoPreload NOTIFY disableVideoPreloadChanged)
    Q_PROPERTY(bool storyAllowScreenshots READ storyAllowScreenshots WRITE setStoryAllowScreenshots NOTIFY storyAllowScreenshotsChanged)
    Q_PROPERTY(bool storyPostToProfile READ storyPostToProfile WRITE setStoryPostToProfile NOTIFY storyPostToProfileChanged)
    Q_PROPERTY(QString storyPrivacyMode READ storyPrivacyMode WRITE setStoryPrivacyMode NOTIFY storyPrivacyModeChanged)
    // Tema dell'app: enum a quattro valori (Silica / Neon / Barbara / Classic). `useNeonTheme`
    // resta come ALIAS di compatibilita' (== appTheme == ThemeNeon) per i
    // componenti non ancora migrati: scriverlo sposta l'enum su Neon o Silica.
    Q_PROPERTY(int appTheme READ appTheme WRITE setAppTheme NOTIFY appThemeChanged)
    Q_PROPERTY(bool useNeonTheme READ useNeonTheme WRITE setUseNeonTheme NOTIFY useNeonThemeChanged)
    // Barbara: alone (Glow) sui titoli. Ha effetto solo con ambience scura;
    // spegnerlo aiuta sui device lenti.
    Q_PROPERTY(bool barbaraGlowTitles READ barbaraGlowTitles WRITE setBarbaraGlowTitles NOTIFY barbaraGlowTitlesChanged)
    // Scritta «R∞Telegram» della home nei temi che la disegnano al neon (Neon e
    // Classic): neon acceso o no, colore dall'ambience o scelto dall'utente
    // (uno per l'ambience scura e uno per quella chiara).
    Q_PROPERTY(bool brandNeonEnabled READ brandNeonEnabled WRITE setBrandNeonEnabled NOTIFY brandNeonChanged)
    Q_PROPERTY(bool brandNeonFollowsTheme READ brandNeonFollowsTheme WRITE setBrandNeonFollowsTheme NOTIFY brandNeonChanged)
    Q_PROPERTY(QString brandNeonColorDark READ brandNeonColorDark WRITE setBrandNeonColorDark NOTIFY brandNeonChanged)
    Q_PROPERTY(QString brandNeonColorLight READ brandNeonColorLight WRITE setBrandNeonColorLight NOTIFY brandNeonChanged)
    // Quando true, chiudere/minimizzare l'app NON riporta lo stack alla Home:
    // riaprendo si resta nella chat aperta. Default false = comportamento storico.
    Q_PROPERTY(bool keepCurrentChatOnMinimize READ keepCurrentChatOnMinimize WRITE setKeepCurrentChatOnMinimize NOTIFY keepCurrentChatOnMinimizeChanged)
    Q_PROPERTY(bool autostartEnabled READ autostartEnabled WRITE setAutostartEnabled NOTIFY autostartEnabledChanged)
    // Ultima versione per cui è stato mostrato il popup "Novità". Vuota = mai
    // mostrato (fresh install / pre-feature).
    Q_PROPERTY(QString lastSeenVersion READ lastSeenVersion WRITE setLastSeenVersion NOTIFY lastSeenVersionChanged)

public:
    enum SponsoredMess {
        SponsoredMessHandle,
        SponsoredMessAutoView,
        SponsoredMessIgnore
    };
    Q_ENUM(SponsoredMess)

    enum AppTheme {
        ThemeSilica = 0,
        ThemeNeon = 1,
        ThemeBarbara = 2,
        ThemeClassic = 3
    };
    Q_ENUM(AppTheme)

    enum NotificationFeedback {
        NotificationFeedbackNone,
        NotificationFeedbackNew,
        NotificationFeedbackAll
    };
    Q_ENUM(NotificationFeedback)

public:
    AppSettings(QObject *parent = Q_NULLPTR);

    bool getSendByEnter() const;
    void setSendByEnter(bool sendByEnter);

    bool getFocusTextAreaAfterSend() const;
    void setFocusTextAreaAfterSend(bool focusTextAreaAfterSend);

    bool getUseOpenWith() const;
    void setUseOpenWith(bool useOpenWith);

    int appTheme() const;
    void setAppTheme(int appTheme);

    bool useNeonTheme() const;
    void setUseNeonTheme(bool useNeonTheme);

    bool barbaraGlowTitles() const;
    void setBarbaraGlowTitles(bool enable);

    bool brandNeonEnabled() const;
    void setBrandNeonEnabled(bool enable);
    bool brandNeonFollowsTheme() const;
    void setBrandNeonFollowsTheme(bool follow);
    QString brandNeonColorDark() const;
    void setBrandNeonColorDark(const QString &color);
    QString brandNeonColorLight() const;
    void setBrandNeonColorLight(const QString &color);

    // Videomessaggi: rotazione scelta dall'utente (0/90/180/270), una per chiave
    // (fotocamera + mirino o file). Serve dove il porting dichiara male il sensore.
    Q_INVOKABLE int videoNoteRotation(const QString &key) const;
    Q_INVOKABLE void setVideoNoteRotation(const QString &key, int degrees);

    // Videochiamate: correzione della rotazione, una per fotocamera.
    int callCameraRotation(bool front) const;
    void setCallCameraRotation(bool front, int degrees);
    // Anteprima a specchio, una per fotocamera (di norma solo la frontale).
    bool callPreviewMirrored(bool front) const;
    void setCallPreviewMirrored(bool front, bool mirrored);

    bool keepCurrentChatOnMinimize() const;
    void setKeepCurrentChatOnMinimize(bool enable);

    bool autostartEnabled() const;
    void setAutostartEnabled(bool enable);

    // Gate soft dei permessi Sailjail (Camera, Microphone, Location, ...): il
    // sandbox di sistema li concede tutti insieme, questo è un controllo
    // applicativo che l'app rispetta PRIMA di usare la risorsa. Default true
    // (concesso) per non cambiare il comportamento di chi non tocca nulla.
    Q_INVOKABLE bool isPermissionGranted(const QString &permission) const;
    Q_INVOKABLE void setPermissionGranted(const QString &permission, bool granted);

    bool showStickersAsEmojis() const;
    void setShowStickersAsEmojis(bool showAsEmojis);

    bool showStickersAsImages() const;
    void setShowStickersAsImages(bool showAsImages);

    bool animateStickers() const;
    void setAnimateStickers(bool animate);

    bool notificationTurnsDisplayOn() const;
    void setNotificationTurnsDisplayOn(bool turnOn);

    bool notificationSoundsEnabled() const;
    void setNotificationSoundsEnabled(bool enable);

    bool notificationSuppressContent() const;
    void setNotificationSuppressContent(bool enable);

    NotificationFeedback notificationFeedback() const;
    void setNotificationFeedback(NotificationFeedback feedback);

    bool notificationAlwaysShowPreview() const;
    void setNotificationAlwaysShowPreview(bool enable);

    bool goToQuotedMessage() const;
    void setGoToQuotedMessage(bool enable);

    bool storageOptimizer() const;
    void setStorageOptimizer(bool enable);

    bool allowInlineBotLocationAccess() const;
    void setAllowInlineBotLocationAccess(bool enable);

    int remainingInteractionHints() const;
    void setRemainingInteractionHints(int remainingHints);

    int remainingDoubleTapHints() const;
    void setRemainingDoubleTapHints(int remainingHints);

    bool onlineOnlyMode() const;
    void setOnlineOnlyMode(bool enable);

    bool delayMessageRead() const;
    void setDelayMessageRead(bool enable);
    bool notificationsEnabled() const;
    void setNotificationsEnabled(bool enable);

    bool notificationStoriesEnabled() const;
    void setNotificationStoriesEnabled(bool enable);
    bool notificationReactionsEnabled() const;
    void setNotificationReactionsEnabled(bool enable);

    bool getFocusTextAreaOnChatOpen() const;
    void setFocusTextAreaOnChatOpen(bool focusTextAreaOnChatOpen);

    SponsoredMess getSponsoredMess() const;
    void setSponsoredMess(SponsoredMess sponsoredMess);

    bool highlightUnreadConversations() const;
    void setHighlightUnreadConversations(bool enable);

    bool coverHideGroupChannelUnread() const;
    void setCoverHideGroupChannelUnread(bool enable);

    bool disableVideoPreload() const;
    void setDisableVideoPreload(bool enable);

    Q_INVOKABLE QStringList recentEmojis() const;
    // 4.1 #6, Editor IA «Always use in this chat»: regola (JSON) per chat, vuota = nessuna.
    // Solo nell'app, come su Telegram Android: TDLib non ha nulla di simile.
    Q_INVOKABLE QString aiEditorChatRule(qlonglong chatId) const;
    Q_INVOKABLE void setAiEditorChatRule(qlonglong chatId, const QString &ruleJson);
    Q_INVOKABLE void addRecentEmoji(const QString &emoji);

    bool storyAllowScreenshots() const;
    void setStoryAllowScreenshots(bool enable);

    bool storyPostToProfile() const;
    void setStoryPostToProfile(bool enable);

    QString storyPrivacyMode() const;
    void setStoryPrivacyMode(const QString &mode);

    QString lastSeenVersion() const;
    void setLastSeenVersion(const QString &version);

    Q_INVOKABLE QStringList storyCustomAudienceUserIds() const;
    Q_INVOKABLE void setStoryCustomAudienceUserIds(const QStringList &ids);

signals:
    void autostartEnabledChanged();
    void sendByEnterChanged();
    void focusTextAreaAfterSendChanged();
    void useOpenWithChanged();
    void showStickersAsEmojisChanged();
    void showStickersAsImagesChanged();
    void animateStickersChanged();
    void notificationTurnsDisplayOnChanged();
    void notificationSoundsEnabledChanged();
    void notificationSuppressContentChanged();
    void notificationFeedbackChanged();
    void notificationAlwaysShowPreviewChanged();
    void goToQuotedMessageChanged();
    void storageOptimizerChanged();
    void allowInlineBotLocationAccessChanged();
    void remainingInteractionHintsChanged();
    void remainingDoubleTapHintsChanged();
    void onlineOnlyModeChanged();
    void delayMessageReadChanged();
    void notificationsEnabledChanged();
    void notificationStoriesEnabledChanged();
    void notificationReactionsEnabledChanged();
    void focusTextAreaOnChatOpenChanged();
    void sponsoredMessChanged();
    void highlightUnreadConversationsChanged();
    void coverHideGroupChannelUnreadChanged();
    void disableVideoPreloadChanged();
    void recentEmojisChanged();
    void storyAllowScreenshotsChanged();
    void storyPostToProfileChanged();
    void storyPrivacyModeChanged();
    void appThemeChanged();
    void useNeonThemeChanged();
    void barbaraGlowTitlesChanged();
    void brandNeonChanged();
    void keepCurrentChatOnMinimizeChanged();
    void permissionsChanged(const QString &permission, bool granted);
    void lastSeenVersionChanged();
    void storyCustomAudienceUserIdsChanged();

private:
    QSettings settings;
};

#endif // APPSETTINGS_H
