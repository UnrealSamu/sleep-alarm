# Sonno Pieno (prototipo di prova)

Il Watch registra il movimento del polso, stima quando ti sei addormentato e lo dice all'iPhone, che imposta la sveglia 8 h 30 dopo.

**Stato: in prova.** Di notte un'automazione di Comandi Rapidi (azione *Cerca la sveglia*, per esempio alle 4:00 e alle 6:00, con *Esegui subito*) avvia l'app iPhone in background. L'app chiama il Watch ogni 15 minuti, riceve l'ora di addormentamento e imposta la sveglia. Il Diario e il Registro mostrano ogni passaggio.

**Durante le prove tieni la tua sveglia normale nell'app Orologio.** Il prototipo non ha una sveglia di sicurezza sua.

## 1. Compilare (gratis, su GitHub)

1. Crea un account su github.com. In *Settings > Emails* attiva **Keep my email addresses private**.
2. In GitHub Desktop: *File > Add local repository*, scegli la cartella `sleep-alarm`, accetta di creare il repository, fai il primo commit.
3. *Publish repository*, togliendo la spunta a **Keep this code private**. Con il codice pubblico le build sui Mac di GitHub sono gratuite e senza limite di credito; chiunque potrà leggere il codice. ([Come GitHub conta i minuti](https://docs.github.com/en/billing/concepts/product-billing/github-actions))
4. Sul sito, scheda *Actions*: attendi la build. Se è rossa, copia l'errore e mandamelo.
5. Se è verde, scarica **SleepAlarm-ipa** in fondo alla pagina della build ed estrai `SleepAlarm.ipa`.

## 2. Installare da Windows

1. Scarica Sideloadly solo da https://sideloadly.io e segui i requisiti indicati lì.
2. Collega l'iPhone con il cavo, trascina `SleepAlarm.ipa` in Sideloadly e inserisci il tuo Apple ID. La password la inserisci tu; è uno strumento di terze parti, quindi puoi usare un Apple ID secondario.
3. Sull'iPhone attiva *Impostazioni > Privacy e sicurezza > Modalità sviluppatore* e autorizza il profilo in *Generali > VPN e gestione dispositivi*.
4. Ogni **7 giorni** va reinstallata.

## 3. Le prove, in ordine

| # | Prova | Superata se |
|---|---|---|
| 1 | L'app compare sul Watch (app Watch dell'iPhone, sezione app disponibili) | Si apre sul Watch |
| 2 | iPhone: *Consenti le sveglie*, poi *Sveglia di prova* (in Dettagli e prove), blocca il telefono | Suona; nota se su iPhone, Watch o entrambi |
| 3 | Watch: apri l'app, consenti il movimento, metti la complicazione sul quadrante (anche su quello della modalità Sonno) | Nel Registro dell'iPhone compaiono righe "Watch:" |
| 4 | Una notte intera, app chiuse senza scorrerle via, iPhone bloccato | Nel Registro ci sono righe "sfondo" durante la notte e "sveglia impostata" |
| 5 | Al mattino confronta l'orario stimato con Salute > Sonno | Differenza accettabile per te |

**La prova 1 è quella più a rischio:** secondo le segnalazioni, installare l'app Watch da Windows con un Apple ID gratuito spesso non riesce. Se fallisce, questa strada si ferma lì.

Dopo le notti di prova mandami il Registro (pulsante di condivisione): serve a tarare le soglie del rilevatore.

## Cosa non c'è ancora

- Lettura di HealthKit (rimandata: con l'Apple ID gratuito può non funzionare).
- Sveglia di sicurezza dell'app.
- Soglie tarate: quelle in `OnsetDetector.swift` sono valori di partenza.
