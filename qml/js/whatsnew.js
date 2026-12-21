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

var version = "4.3";

var changelogByLang = {
    "it": [
        "Storie come su Telegram Android: un video o una foto orizzontale non viene più tagliato. Lo vedi intero su una tela verticale, con lo sfondo sfumato nei suoi colori o sfocato; lo sposti con un dito e lo ingrandisci con due, o scegli Adatta e Riempi.",
        "Video nelle storie: tagli inizio e fine (fino a 60 secondi, quindi anche un video più lungo si può pubblicare), scegli il fotogramma di copertina e puoi pubblicarlo senza audio.",
        "Tema Classic: la scritta RooTelegram nella home si accende al neon. In Impostazioni > Aspetto puoi spegnere il neon e sceglierne il colore, che altrimenti segue quello dell'ambience; vale anche per le scritte al neon del tema Neon.",
        "Tema Classic: selezionando un messaggio, il fumetto non si stringe più a una lettera per riga."
    ],
    "en": [
        "Stories like on Telegram Android: a landscape video or photo is no longer cropped. You see it whole on a vertical canvas, over a gradient of its colours or a blurred background; drag it with one finger and zoom with two, or pick Fit and Fill.",
        "Videos in stories: trim the start and end (up to 60 seconds, so longer videos can be posted too), choose the cover frame and post without sound if you like.",
        "Classic theme: the RooTelegram title on the home page lights up as a neon sign. In Settings > Appearance you can turn the neon off and pick its colour, which otherwise follows the ambience; this also applies to the neon texts of the Neon theme.",
        "Classic theme: selecting a message no longer squeezes its bubble to one letter per line."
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
