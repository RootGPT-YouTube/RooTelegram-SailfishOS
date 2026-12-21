# Forked in 2026 by RootGPT
#
# This file is part of RooTelegram, a fork of the Fernschreiber project
# (https://github.com/Wunderfitz/harbour-fernschreiber), which is
# licensed under the GNU General Public License v3.0. The original
# license is available at:
# https://github.com/Wunderfitz/harbour-fernschreiber/blob/master/LICENSE

# NOTICE:
#
# Application name defined in TARGET has a corresponding QML filename.
# If name defined in TARGET is changed, the following needs to be done
# to match new name:
#   - corresponding QML filename must be changed
#   - desktop icon filename must be changed
#   - desktop filename must be changed
#   - icon definition filename in desktop file must be changed
#   - translation filenames have to be changed

# The name of your application
TARGET = harbour-rootelegram

# Single source of truth per la versione: bumpa qui e build-rpm.sh +
# rpm/*.{spec,yaml} vengono sincronizzati al build; AboutPage la legge
# via il context property `appVersion` esposto da main.cpp.
# NB: usiamo RT_APP_VERSION (non `VERSION`) perché qmake tratta `VERSION`
# come variabile riservata e su template app la riduce a major.minor
# quando viene espansa con $$VERSION, troncando il patch.
RT_APP_VERSION = 4.3
VERSION = $$RT_APP_VERSION

CONFIG += sailfishapp sailfishapp_i18n c++17


PKGCONFIG += nemonotifications-qt5 zlib openssl glib-2.0

QT += core dbus sql multimedia positioning
# [4.1] QPlatformFontDatabase::registerFont per i font Noto (vedi registerNotoWritingSystems in main)
QT += gui-private

DEFINES += QT_STATICPLUGIN
DEFINES += APP_VERSION=\\\"$$RT_APP_VERSION\\\"

SOURCES += src/harbour-rootelegram.cpp \
    src/appsettings.cpp \
    src/boolfiltermodel.cpp \
    src/longpressarea.cpp \
    src/chatpermissionfiltermodel.cpp \
    src/chatlistmodel.cpp \
    src/archivedchatsmodel.cpp \
    src/chatfoldersmodel.cpp \
    src/chatmodel.cpp \
    src/contactsmodel.cpp \
    src/storiesmodel.cpp \
    src/videotranscoder.cpp \
    src/unifiedpushmanager.cpp \
    src/dbusadaptor.cpp \
    src/dbusapplicationadaptor.cpp \
    src/dbusinterface.cpp \
    src/emojisearchworker.cpp \
    src/composerformatter.cpp \
    src/oggopus.cpp \
    src/rootelegramutils.cpp \
    src/livelocationmanager.cpp \
    src/knownusersmodel.cpp \
    src/mceinterface.cpp \
    src/namedaction.cpp \
    src/notificationmanager.cpp \
    src/processlauncher.cpp \
    src/stickermanager.cpp \
    src/tdlibfile.cpp \
    src/tdlibreceiver.cpp \
    src/tdlibwrapper.cpp \
    src/systemcallbridge.cpp \
    src/textfiltermodel.cpp \
    src/tgsplugin.cpp \
    src/qrimageprovider.cpp \
    src/qrcodegen/qrcodegen.cpp

DISTFILES += qml/harbour-rootelegram.qml \
    qml/components/qmldir \
    qml/components/BarbaraTheme.qml \
    qml/components/NeonStyle.qml \
    qml/components/BarbaraBackground.qml \
    qml/components/ChatWallpaper.qml \
    qml/components/BarbaraFilterBand.qml \
    qml/components/AudioPreview.qml \
    qml/components/BackgroundImage.qml \
    qml/components/ChatListViewItem.qml \
    qml/components/ContactSync.qml \
    qml/components/DocumentPreview.qml \
    qml/components/GamePreview.qml \
    qml/components/ImagePreview.qml \
    qml/components/InformationEditArea.qml \
    qml/components/InformationTextItem.qml \
    qml/components/BotKeyboard.qml \
    qml/components/InReplyToRow.qml \
    qml/components/InlineQuery.qml \
    qml/components/LocationPreview.qml \
    qml/components/MessageListViewItem.qml \
    qml/components/MessageListViewItemSimple.qml \
    qml/components/MessageOverlayFlickable.qml \
    qml/components/MessageViaLabel.qml \
    qml/components/MultilineEmojiLabel.qml \
    qml/components/PinnedMessageItem.qml \
    qml/components/PlaybackSpeedButton.qml \
    qml/components/PollPreview.qml \
    qml/components/PressEffect.qml \
    qml/components/ProfilePictureList.qml \
    qml/components/ReplyMarkupButtons.qml \
    qml/components/EmojiPicker.qml \
    qml/components/StickerPicker.qml \
    qml/components/PhotoTextsListItem.qml \
    qml/components/StickerSetOverlay.qml \
    qml/components/TDLibImage.qml \
    qml/components/TDLibMinithumbnail.qml \
    qml/components/TDLibPhoto.qml \
    qml/components/TDLibThumbnail.qml \
    qml/components/MessageRecorder.qml \
    qml/components/ReactionPopup.qml \
    qml/components/VideoNoteOverlay.qml \
    qml/components/chatInformationPage/ChatInformationPageContent.qml \
    qml/components/chatInformationPage/ChatInformationProfilePicture.qml \
    qml/components/chatInformationPage/ChatInformationTabItemBase.qml \
    qml/components/chatInformationPage/ChatInformationTabItemDebug.qml \
    qml/components/chatInformationPage/ChatInformationTabItemFilteredMessages.qml \
    qml/components/chatInformationPage/ChatInformationTabItemMembersGroups.qml \
    qml/components/chatInformationPage/ChatInformationTabItemSettings.qml \
    qml/components/chatInformationPage/ChatInformationTabView.qml \
    qml/components/chatInformationPage/EditGroupChatPermissionsColumn.qml \
    qml/components/chatInformationPage/EditSuperGroupSlowModeColumn.qml \
    qml/components/inlineQueryResults/InlineQueryResult.qml \
    qml/components/inlineQueryResults/InlineQueryResultAnimation.qml \
    qml/components/inlineQueryResults/InlineQueryResultArticle.qml \
    qml/components/inlineQueryResults/InlineQueryResultAudio.qml \
    qml/components/inlineQueryResults/InlineQueryResultContact.qml \
    qml/components/inlineQueryResults/InlineQueryResultDefaultBase.qml \
    qml/components/inlineQueryResults/InlineQueryResultDocument.qml \
    qml/components/inlineQueryResults/InlineQueryResultGame.qml \
    qml/components/inlineQueryResults/InlineQueryResultLocation.qml \
    qml/components/inlineQueryResults/InlineQueryResultPhoto.qml \
    qml/components/inlineQueryResults/InlineQueryResultSticker.qml \
    qml/components/inlineQueryResults/InlineQueryResultVenue.qml \
    qml/components/inlineQueryResults/InlineQueryResultVideo.qml \
    qml/components/inlineQueryResults/InlineQueryResultVoiceNote.qml \
    qml/components/messageContent/MessageAnimatedEmoji.qml \
    qml/components/messageContent/MessageAnimation.qml \
    qml/components/messageContent/MessageAudio.qml \
    qml/components/messageContent/MessageContentBase.qml \
    qml/components/messageContent/MessageContentFileInfoBase.qml \
    qml/components/messageContent/MessageDocument.qml \
    qml/components/messageContent/MessageGame.qml \
    qml/components/messageContent/MessageLocation.qml \
    qml/components/messageContent/MessageLiveLocation.qml \
    qml/components/messageContent/MessagePhoto.qml \
    qml/components/messageContent/MessagePhotoAlbum.qml \
    qml/components/messageContent/MessageRichMessage.qml \
    qml/components/messageContent/MessagePoll.qml \
    qml/components/messageContent/MessageSticker.qml \
    qml/components/messageContent/MessageVenue.qml \
    qml/components/messageContent/MessageVideoAlbum.qml \
    qml/components/messageContent/MessageVideoNote.qml \
    qml/components/messageContent/MessageVideo.qml \
    qml/components/messageContent/MessageVoiceNote.qml \
    qml/components/messageContent/SponsoredMessage.qml \
    qml/components/messageContent/WebPagePreview.qml \
    qml/components/messageContent/mediaAlbumPage/FullscreenOverlay.qml \
    qml/components/messageContent/mediaAlbumPage/PhotoComponent.qml \
    qml/components/messageContent/mediaAlbumPage/VideoComponent.qml \
    qml/components/messageContent/mediaAlbumPage/ZoomArea.qml \
    qml/components/messageContent/mediaAlbumPage/ZoomImage.qml \
    qml/components/settingsPage/Accordion.qml \
    qml/components/settingsPage/AccordionItem.qml \
    qml/components/settingsPage/ResponsiveGrid.qml \
    qml/components/settingsPage/SettingsAppearance.qml \
    qml/components/settingsPage/SettingsAbout.qml \
    qml/components/settingsPage/SettingsBehavior.qml \
    qml/components/settingsPage/SettingsConnection.qml \
    qml/components/settingsPage/SettingsPrivacy.qml \
    qml/components/settingsPage/SettingsSession.qml \
    qml/components/settingsPage/SettingsStorage.qml \
    qml/components/settingsPage/SettingsUserProfile.qml \
    qml/js/albumlayout.js \
    qml/js/debug.js \
    qml/js/functions.js \
    qml/pages/ChatBackgroundsPage.qml \
    qml/pages/ChatInformationPage.qml \
    qml/pages/ChatJoinRequestsPage.qml \
    qml/pages/ChatPage.qml \
    qml/pages/ChatSelectionPage.qml \
    qml/pages/CoverPage.qml \
    qml/pages/DebugPage.qml \
    qml/pages/InitializationPage.qml \
    qml/pages/MediaAlbumPage.qml \
    qml/pages/MessageSearchPage.qml \
    qml/pages/NewChatPage.qml \
    qml/pages/OverviewPage.qml \
    qml/pages/AboutPage.qml \
    qml/pages/AddChatMembersPage.qml \
    qml/pages/AllScheduledMessagesPage.qml \
    qml/pages/BlacklistPage.qml \
    qml/pages/ReorderPinnedChatsPage.qml \
    qml/pages/ChatRecentActionsPage.qml \
    qml/pages/GroupTypePage.qml \
    qml/pages/SupergroupMembersPage.qml \
    qml/pages/PinScopeDialog.qml \
    qml/pages/PollCreationPage.qml \
    qml/pages/RichMessageComposerPage.qml \
    qml/pages/RichMessageUserPickerPage.qml \
    qml/components/RichMessageFlow.qml \
    qml/pages/PromoteAdminDialog.qml \
    qml/pages/PollResultsPage.qml \
    qml/pages/ScheduleMessageDialog.qml \
    qml/pages/SearchChatsPage.qml \
    qml/pages/SelectDiscussionGroupPage.qml \
    qml/pages/SettingsPage.qml \
    qml/pages/ProxyListPage.qml \
    qml/pages/AddProxyDialog.qml \
    qml/pages/ChannelAppearancePage.qml \
    qml/pages/ChannelStatisticsPage.qml \
    qml/pages/VideoPage.qml \
    qml/pages/StoriesPage.qml \
    rpm/harbour-rootelegram.changes \
    rpm/harbour-rootelegram.spec \
    rpm/harbour-rootelegram.yaml \
    translations/*.ts \
    harbour-rootelegram.desktop

SAILFISHAPP_ICONS = 86x86 108x108 128x128 172x172 256x256

TRANSLATIONS += translations/harbour-rootelegram-it.ts \
                translations/harbour-rootelegram-en.ts \
                translations/harbour-rootelegram-de.ts \
                translations/harbour-rootelegram-pl.ts \
                translations/harbour-rootelegram-ru.ts \
                translations/harbour-rootelegram-fr.ts \
                translations/harbour-rootelegram-sk.ts

equals(QT_ARCH, arm) {
    message(Building ARM)
    TARGET_ARCHITECTURE = armv7hl
}
equals(QT_ARCH, i386) {
    message(Building i486)
    TARGET_ARCHITECTURE = i486
}
equals(QT_ARCH, arm64){
    message(Building aarch64)
    TARGET_ARCHITECTURE = aarch64
}

INCLUDEPATH += $$PWD/tdlib/include
DEPENDPATH += $$PWD/tdlib/include
LIBS += -L$$PWD/tdlib/$${TARGET_ARCHITECTURE}/lib/ -ltdjson
# libtdjson: spediamo nell'RPM SOLO il file reale versionato (es. libtdjson.so.1.8.62)
# e creiamo `libtdjson.so` come SYMLINK a install-time. Prima copiavamo l'INTERA dir
# lib/, che conteneva DUE copie reali identiche del .so (~32MB sprecati nell'RPM, e
# contro le regole di packaging). Il glob `libtdjson.so.*` e' arch-aware:
# tutte e tre le arch -> .so.1.8.67 (master d1085f9ce, costruita da noi con
# build-deps/build-tdlib.sh). ⚠️ In ogni tdlib/<arch>/lib deve esserci UN SOLO
# libtdjson.so.<versione>: con due, il glob le prenderebbe entrambe.
TDJSON_REAL = $$files($$PWD/tdlib/$${TARGET_ARCHITECTURE}/lib/libtdjson.so.*)
TDJSON_SONAME = $$basename(TDJSON_REAL)
telegram.files = $$TDJSON_REAL
telegram.path = /usr/share/$${TARGET}/lib

# Symlink libtdjson.so -> <soname reale> creato in fase di install (no copia duplicata).
tdjsonsymlink.path = /usr/share/$${TARGET}/lib
tdjsonsymlink.extra = test -d $(INSTALL_ROOT)/usr/share/$${TARGET}/lib || mkdir -p $(INSTALL_ROOT)/usr/share/$${TARGET}/lib; ln -sf $$TDJSON_SONAME $(INSTALL_ROOT)/usr/share/$${TARGET}/lib/libtdjson.so
tdjsonsymlink.CONFIG += no_check_exist

# ffmpeg minimale bundlato (per normalizzare i video landscape in storie 9:16).
# Installo la dir `bin` così la copia ricorsiva preserva il bit +x del binario.
# Solo se presente per l'arch (i486 non ha il binario → niente transcode storie).
exists($$PWD/ffmpeg/$${TARGET_ARCHITECTURE}/bin) {
    ffmpegbin.files = $$PWD/ffmpeg/$${TARGET_ARCHITECTURE}/bin
    ffmpegbin.path = /usr/share/$${TARGET}
    INSTALLS += ffmpegbin

    # Il binario ffmpeg è GPL v2+ (libx264): la sua licenza deve viaggiare
    # con l'RPM, non solo nel repo sorgente.
    ffmpeglicense.files = $$PWD/ffmpeg/LICENSE
    ffmpeglicense.path = /usr/share/$${TARGET}/ffmpeg
    INSTALLS += ffmpeglicense
}

# COMPATIBILITÀ SFOS 5.0 + 5.1: il binario linka libavcodec/libavutil/libvpx di
# SISTEMA, che su 5.1 hanno SONAME diversi (es. libvpx.so.9 -> .so.12). Per un RPM
# unico spediamo NOSTRE copie (dello stack ffmpeg 5.0) in /usr/share/<app>/lib e le
# carichiamo via il DT_RPATH del binario (transitivo). Lo spec esclude i requisiti
# di sistema su questi SONAME. Solo per le arch che hanno la cartella pronta.
exists($$PWD/bundledlibs/$${TARGET_ARCHITECTURE}) {
    bundledlibs.files = $$files($$PWD/bundledlibs/$${TARGET_ARCHITECTURE}/*.so.*)
    bundledlibs.path = /usr/share/$${TARGET}/lib
    INSTALLS += bundledlibs

    # Licenze delle librerie bundlate (LGPL ffmpeg + BSD codec): spedite con l'RPM.
    bundledlicenses.files = $$files($$PWD/bundledlibs/licenses/*)
    bundledlicenses.path = /usr/share/$${TARGET}/licenses/bundled
    INSTALLS += bundledlicenses
}

# Conformità licenze: il testo GPLv3 dell'app e il NOTICE con tutte le
# dipendenze (GPL/LGPL/MIT) devono essere raggiungibili da chi riceve l'RPM.
licenses.files = $$PWD/LICENSE $$PWD/NOTICE
licenses.path = /usr/share/$${TARGET}/licenses
# Script chiamato dallo scriptlet RPM per riavviare voicecall-manager, senza
# il quale il plugin provider resterebbe inerte fino al reboot.
voicecallrestart.files = $$PWD/bin/restart-voicecall.sh
voicecallrestart.path = /usr/share/$${TARGET}/bin
INSTALLS += voicecallrestart

INSTALLS += licenses

# [2.8.8] Servizio systemd utente per l'autostart in background al boot del device.
# Abilitato di default dallo scriptlet %posttrans (systemctl --global enable);
# il toggle in Impostazioni crea/rimuove il marker che il servizio controlla.
systemdservice.files = $$PWD/harbour-rootelegram.service
systemdservice.path = /usr/lib/systemd/user
INSTALLS += systemdservice

# UnifiedPush (BETA): attivazione D-Bus del connettore, usata da Foghorn per
# avviare l'app chiusa quando arriva una sveglia push (vedi il file).
unifiedpushservice.files = $$PWD/org.unifiedpush.Connector.rootelegram.service
unifiedpushservice.path = /usr/share/dbus-1/services
INSTALLS += unifiedpushservice

# Permesso sailjail per aprire i link in RooTitanium («Apri link»): senza, la
# sandbox nasconde il suo servizio D-Bus. Vedi il file.
rootitaniumpermission.files = $$PWD/RooTitaniumOpenUrl.permission
rootitaniumpermission.path = /etc/sailjail/permissions
INSTALLS += rootitaniumpermission

# QR Code generator library (Nayuki, MIT): compilata nell'app per il login QR.
qrcodegenlicense.files = $$PWD/src/qrcodegen/LICENSE
qrcodegenlicense.path = /usr/share/$${TARGET}/licenses/qrcodegen
INSTALLS += qrcodegenlicense

# rlottie: MIT, ma con parti importate sotto altre licenze (FreeType, Skia,
# pixman, stb, RapidJSON, MPL 2.0) che chiedono di accompagnare il binario con
# i loro testi. La cartella rlottie/ non e' tracciata in git, quindi senza
# questa riga i testi non arriverebbero a nessuno.
rlottielicense.files = $$PWD/rlottie/COPYING $$files($$PWD/rlottie/licenses/*)
rlottielicense.path = /usr/share/$${TARGET}/licenses/rlottie
INSTALLS += rlottielicense


gui.files = qml
gui.path = /usr/share/$${TARGET}

images.files = images
images.path = /usr/share/$${TARGET}

# [4.1] Font Noto per gli alfabeti che nessun font di SailfishOS copre (runico,
# copto, cherokee, etiopico, canadese, glagolitico, tibetano, khmer, ...): senza,
# un nome come «ᚠᚢᚺᛈᚱ» non si disegna affatto. Caricati all'avvio con
# QFontDatabase::addApplicationFont (main) e usati da fontconfig come ripiego.
# Licenza SIL OFL 1.1: il testo va con i font.
notofonts.files = $$files($$PWD/fonts/noto/*.ttf)
notofonts.path = /usr/share/$${TARGET}/fonts
notolicense.files = $$PWD/fonts/noto/OFL.txt
notolicense.path = /usr/share/$${TARGET}/licenses/noto
INSTALLS += notofonts notolicense

# Toni telefonici per le chiamate vocali uscenti (ringback "libero" + occupato).
sounds.files = sounds
sounds.path = /usr/share/$${TARGET}

ICONPATH = /usr/share/icons/hicolor

86.png.path = $${ICONPATH}/86x86/apps/
86.png.files += icons/86x86/harbour-rootelegram.png

108.png.path = $${ICONPATH}/108x108/apps/
108.png.files += icons/108x108/harbour-rootelegram.png

128.png.path = $${ICONPATH}/128x128/apps/
128.png.files += icons/128x128/harbour-rootelegram.png

172.png.path = $${ICONPATH}/172x172/apps/
172.png.files += icons/172x172/harbour-rootelegram.png

256.png.path = $${ICONPATH}/256x256/apps/
256.png.files += icons/256x256/harbour-rootelegram.png

rootelegram.desktop.path = /usr/share/applications/
rootelegram.desktop.files = harbour-rootelegram.desktop

# Handler degli schemi tg:/t.me in un .desktop SEPARATO e nascosto (NoDisplay),
# NON nel launcher principale: metterlo nel desktop principale dirotta il tap
# sull'icona verso il content-action (openUrl) e l'app non mostra la finestra.
# Questo file replica quello che la vecchia initializeOpenWith() scriveva a
# runtime in ~/.local/share/applications (funzionava su 5.0), ma spedito
# dall'RPM funziona anche dentro il sandbox Sailjail di 5.1.
openurl.desktop.path = /usr/share/applications/
openurl.desktop.files = harbour-rootelegram-open-url.desktop

database.files = db
database.path = /usr/share/$${TARGET}

INSTALLS += telegram tdjsonsymlink 86.png 108.png 128.png 172.png 256.png \
            rootelegram.desktop openurl.desktop gui images sounds database

HEADERS += \
    src/appsettings.h \
    src/boolfiltermodel.h \
    src/longpressarea.h \
    src/chatpermissionfiltermodel.h \
    src/chatlistmodel.h \
    src/archivedchatsmodel.h \
    src/chatfoldersmodel.h \
    src/chatmodel.h \
    src/contactsmodel.h \
    src/storiesmodel.h \
    src/videotranscoder.h \
    src/unifiedpushmanager.h \
    src/dbusadaptor.h \
    src/dbusapplicationadaptor.h \
    src/dbusinterface.h \
    src/debuglog.h \
    src/debuglogjs.h \
    src/emojisearchworker.h \
    src/composerformatter.h \
    src/oggopus.h \
    src/rootelegramutils.h \
    src/livelocationmanager.h \
    src/knownusersmodel.h \
    src/mceinterface.h \
    src/namedaction.h \
    src/notificationmanager.h \
    src/processlauncher.h \
    src/stickermanager.h \
    src/tdlibfile.h \
    src/tdlibreceiver.h \
    src/tdlibsecrets.h \
    src/tdlibwrapper.h \
    src/systemcallbridge.h \
    src/textfiltermodel.h \
    src/tgsplugin.h \
    src/qrimageprovider.h \
    src/qrcodegen/qrcodegen.hpp

# https://github.com/Samsung/rlottie.git

RLOTTIE_CONFIG = $${PWD}/rlottie/src/vector/config.h
PRE_TARGETDEPS += $${RLOTTIE_CONFIG}
QMAKE_EXTRA_TARGETS += rlottie_config

rlottie_config.target = $${RLOTTIE_CONFIG}
rlottie_config.commands = touch $${RLOTTIE_CONFIG} # Empty config is fine

DEFINES += LOTTIE_THREAD_SUPPORT

INCLUDEPATH += \
    rlottie/inc \
    rlottie/src/vector \
    rlottie/src/vector/freetype

SOURCES += \
    rlottie/src/lottie/lottieanimation.cpp \
    rlottie/src/lottie/lottieitem.cpp \
    rlottie/src/lottie/lottieitem_capi.cpp \
    rlottie/src/lottie/lottiekeypath.cpp \
    rlottie/src/lottie/lottieloader.cpp \
    rlottie/src/lottie/lottiemodel.cpp \
    rlottie/src/lottie/lottieparser.cpp

SOURCES += \
    rlottie/src/vector/freetype/v_ft_math.cpp \
    rlottie/src/vector/freetype/v_ft_raster.cpp \
    rlottie/src/vector/freetype/v_ft_stroker.cpp \
    rlottie/src/vector/stb/stb_image.cpp \
    rlottie/src/vector/varenaalloc.cpp \
    rlottie/src/vector/vbezier.cpp \
    rlottie/src/vector/vbitmap.cpp \
    rlottie/src/vector/vbrush.cpp \
    rlottie/src/vector/vdasher.cpp \
    rlottie/src/vector/vdrawable.cpp \
    rlottie/src/vector/vdrawhelper.cpp \
    rlottie/src/vector/vdrawhelper_common.cpp \
    rlottie/src/vector/vdrawhelper_neon.cpp \
    rlottie/src/vector/vdrawhelper_sse2.cpp \
    rlottie/src/vector/vmatrix.cpp \
    rlottie/src/vector/vimageloader.cpp \
    rlottie/src/vector/vinterpolator.cpp \
    rlottie/src/vector/vpainter.cpp \
    rlottie/src/vector/vpath.cpp \
    rlottie/src/vector/vpathmesure.cpp \
    rlottie/src/vector/vraster.cpp \
    rlottie/src/vector/vrle.cpp

NEON = $$system(g++ -dM -E -x c++ - < /dev/null | grep __ARM_NEON__)
SSE2 = $$system(g++ -dM -E -x c++ - < /dev/null | grep __SSE2__)

!isEmpty(NEON) {
    message(Using NEON render functions)
    SOURCES += rlottie/src/vector/pixman/pixman-arm-neon-asm.S
} else {
    !isEmpty(SSE2) {
        message(Using SSE2 render functions)
        SOURCES += rlottie/src/vector/vdrawhelper_sse2.cpp
    } else {
        message(Using default render functions)
    }
}

# ── Chiamate vocali (tgcalls + tg_owt) — T0 wire-up, OPT-IN ───────────────────
# Abilitare con:  qmake CONFIG+=rt_voicecalls
# Attivo su arm64 E arm (armv7hl): esistono i prebuild vendor/tg_owt/prebuilds/
# per entrambi. Su i486 no, quindi li' lo scope e' un no-op automatico.
# ⚠️ I commenti precedenti dicevano "solo arm64" ed erano rimasti indietro
# rispetto alla condizione qui sotto: e' costato una guardia %ifarch sbagliata
# nello spec, che avrebbe lasciato armv7hl senza il plugin voicecall (2026-08-15).
CONFIG += rt_voicecalls
rt_voicecalls {
    equals(QT_ARCH, arm64)|equals(QT_ARCH, arm) {
        message(Voice calls: tgcalls + tg_owt abilitati ($$QT_ARCH))
        DEFINES += RT_VOICE_CALLS
        # tg_owt 321515 (e tgcalls TGCALLS_USE_STD_OPTIONAL) richiedono C++17/20:
        # forziamo -std=gnu++2a come Yottagram, appeso in coda così vince su
        # eventuali -std precedenti dell'mkspec SDK.
        QMAKE_CXXFLAGS += -std=gnu++2a
        HEADERS += src/callmanager.h
        SOURCES += src/callmanager.cpp
        # V1 videochiamate: sonda cattura camera (QtMultimedia → I420 libyuv).
        HEADERS += src/cameracaptureprobe.h
        SOURCES += src/cameracaptureprobe.cpp
        # V3 videochiamate: platform interface Sailfish (sostituisce il fake),
        # track source broadcaster + capturer camera che feeda tgcalls.
        HEADERS += src/videocalls/sailfishvideotracksource.h \
                   src/videocalls/callcameragrabber.h \
                   src/videocalls/sailfishvideocapturer.h \
                   src/videocalls/sailfishinterface.h \
                   src/videocalls/callvideorenderer.h
        SOURCES += src/videocalls/callcameragrabber.cpp \
                   src/videocalls/sailfishvideocapturer.cpp \
                   src/videocalls/sailfishinterface.cpp \
                   src/videocalls/callvideorenderer.cpp
        # Stub openh264 (encoder H264): il target SDK non ha libopenh264 e
        # serve solo alle video-chiamate; per le voice call non è mai chiamato.
        SOURCES += src/openh264_stub.cpp
        include(vendor/tg_owt/abseil-cpp.pri)
        include(vendor/tg_owt/tg_owt.pri)
        include(vendor/tgcalls/tgcalls.pri)
        # Dipendenze esterne non coperte dai .pri (raffinare in base al link).
        # Dipendenze esterne della libtg_owt.a precompilata. Nessuna ha
        # dev-symlink/.pc nel target SDK → link per soname esatto.
        #  opus  -> audio codec ; vpx -> VP8/VP9 ; avcodec/avutil -> H264 (ffmpeg)
        LIBS += -lssl -lcrypto -lz -lpulse \
                -l:libopus.so.0 \
                -l:libvpx.so.9 \
                -l:libavcodec.so.59 \
                -l:libavutil.so.57
    } else {
        warning(rt_voicecalls richiesto ma QT_ARCH non e arm/arm64: scope ignorato)
    }
}
