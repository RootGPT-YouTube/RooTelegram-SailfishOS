.pragma library

// Contenuto del popup "Novità" mostrato una-tantum dopo ogni aggiornamento.
// >>> AGGIORNARE A OGNI RELEASE <<< (fa parte della pipeline /rilascia).
//
// - version:       deve combaciare con RT_APP_VERSION nel .pro.
// - changelogByLang: oggetto { "<codice lingua>": [ ...stringhe... ] }.
// - messageByLang:   oggetto { "<codice lingua>": "<messaggio>" }; "" = nessuno.
//
// Il testo NON passa da qsTr (i .pragma library non hanno contesto di
// traduzione): è scritto direttamente qui, una voce per lingua. Il dialog
// sceglie la lingua dell'app (codice a 2 lettere da Qt.locale()) tramite i
// getter qui sotto, con FALLBACK a "en" se quella lingua non è presente.
// Scrivi almeno "it" + "en"; le altre lingue sono opzionali (mostrano "en").

var version = "4.1.3";

var changelogByLang = {
    "it": [
        "4.1.3: corretta la traduzione degli articoli per chi non ha Telegram Premium (compariva l'errore «RICH_MESSAGE_UNSUPPORTED»).",
        "4.1.2: le foto non spariscono più dopo essere usciti da una chat: aprendole a schermo intero non resta più lo schermo nero con la rotellina.",
        "4.1.1: nelle chiamate, un contatto senza foto non mostra più l'avatar della persona chiamata prima.",
        "Traduci la chat: nelle chat in un'altra lingua compare la barra «Traduci in italiano» e i messaggi si leggono già tradotti (con Telegram Premium). Puoi nasconderla e richiamarla dal menu della chat con «Traduci».",
        "Editor IA: il pulsante ✦Ai nel campo di scrittura traduce, riscrive in uno stile (anche i tuoi, che puoi creare) e corregge il testo, come su Telegram per Android. Con «Usa sempre in questa chat» ogni messaggio parte già riscritto.",
        "Anche gli articoli ora si possono tradurre, con titoli e link al loro posto.",
        "Nuovo menu degli allegati: tutte le voci a colpo d'occhio, senza scorrere. E c'è la fotocamera: scatta una foto e inviala subito (per i selfie anche «Specchia»).",
        "I pulsanti di formattazione si leggono bene anche sopra gli sfondi con foto.",
        "Nomi scritti in alfabeti rari (rune, copto, cherokee, etiope…) ora visibili.",
        "Quando una funzione richiede Telegram Premium, RooTelegram te lo dice invece di non fare nulla."
    ],
    "en": [
        "4.1.3: fixed article translation for users without Telegram Premium (the error «RICH_MESSAGE_UNSUPPORTED» was shown).",
        "4.1.2: photos no longer vanish after leaving a chat: opening them full screen no longer leaves a black screen with a spinner.",
        "4.1.1: in calls, a contact without a photo no longer shows the avatar of the previous caller.",
        "Translate chat: in chats in another language a «Translate to …» bar appears and messages are shown already translated (with Telegram Premium). You can hide it and bring it back from the chat menu with «Translate».",
        "AI Editor: the ✦Ai button in the message field translates, rewrites in a style (including your own, which you can create) and fixes your text, like on Telegram for Android. With «Always use in this chat» every message is sent rewritten.",
        "Articles can now be translated too, with headings and links in place.",
        "New attachment menu: every option at a glance, no scrolling. And there is a camera: take a photo and send it right away (selfies can also be mirrored).",
        "Formatting buttons are now readable on top of photo backgrounds too.",
        "Names written in rare alphabets (runes, Coptic, Cherokee, Ethiopic…) are now visible.",
        "When a feature needs Telegram Premium, RooTelegram now tells you instead of doing nothing."
    ]
};

// Vuoto: il messaggio del popup sta DOPO l'elenco, e la cosa da leggere per prima
// (il tema Classic, nella 4.0) e' gia' la prima voce dell'elenco (richiesta dell'utente).
var messageByLang = {
    "it": "",
    "en": "",
};

// Restituisce il changelog/messaggio per la lingua data (codice a 2 lettere),
// con fallback a "en". Usati dal WhatsNewDialog.
function changelogFor(lang) {
    return changelogByLang[lang] || changelogByLang["en"];
}

function messageFor(lang) {
    return (lang in messageByLang) ? messageByLang[lang] : messageByLang["en"];
}
