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

var version = "4.2.1";

var changelogByLang = {
    "it": [
        "Riascolta i messaggi vocali prima di inviarli: mentre registri, scorri in alto fino al lucchetto e premi Stop. Puoi ascoltare il messaggio, spostarti in un punto qualsiasi, inviarlo o buttarlo.",
        "Non avevi finito? Il microfono rosso riprende la registrazione da dove eri rimasto, tutte le volte che vuoi: parte un unico vocale."
    ],
    "en": [
        "Listen to your voice messages before sending them: while recording, slide up to the lock and press Stop. You can listen to the message, jump to any point, send it or discard it.",
        "Not finished? The red microphone resumes recording where you left off, as many times as you like: a single voice message is sent."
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
