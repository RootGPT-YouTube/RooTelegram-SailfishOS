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

var version = "4.2";

var changelogByLang = {
    "it": [
        "Videomessaggi: con la casella di testo vuota, al posto della freccia c'è il microfono; un tocco lo cambia in videocamera. Tienila premuta, scegli la fotocamera e il video parte: poi puoi rivederlo, inviarlo o buttarlo. Se esce storto, il tasto di rotazione lo raddrizza e ricorda la scelta.",
        "Vocali più rapidi: tieni premuto il microfono per registrare e rilascia per inviare. Scorri a sinistra per annullare, verso l'alto per togliere il dito e continuare. La voce «Vocale» non è più tra gli allegati.",
        "Reazioni con un tocco: toccando un messaggio ricevuto compare un fumetto di emoji accanto al dito. La freccia le mostra tutte e, con Telegram Premium, anche i tuoi pacchetti di emoji.",
        "Le reazioni con emoji premium ora si vedono sotto i messaggi.",
        "Il menu di un messaggio si apre tenendo premuto ovunque: su GIF, video, foto e anche nello spazio accanto ai messaggi brevi.",
        "I video partono e vanno in pausa con un tocco sull'anteprima.",
        "Corretto: «Elimina per tutti» ed «Elimina solo per me» non cancellavano il messaggio.",
        "Per programmare un messaggio scrivilo e poi tieni premuta la freccia di invio."
    ],
    "en": [
        "Video messages: when the text field is empty, the arrow becomes a microphone; a tap turns it into a camera. Hold it, choose the camera and recording starts: then you can watch it, send it or discard it. If it comes out sideways, the rotate button fixes it and remembers your choice.",
        "Quicker voice messages: hold the microphone to record and release to send. Slide left to cancel, slide up to lift your finger and keep recording. «Voice» is no longer among the attachments.",
        "Reactions with one tap: tapping a message you received shows an emoji bubble next to your finger. The arrow shows them all and, with Telegram Premium, your own emoji packs too.",
        "Reactions with premium emoji are now visible below messages.",
        "The message menu opens by holding anywhere: on GIFs, videos, photos and even in the space next to short messages.",
        "Videos play and pause with a tap on the preview.",
        "Fixed: «Delete for everyone» and «Delete for me» did not delete the message.",
        "To schedule a message, write it and then hold the send arrow."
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
