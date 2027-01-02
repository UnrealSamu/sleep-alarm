# Sonno Pieno (prototipo di prova)

Il Watch registra il movimento del polso e stima quando ti sei addormentato. L'iPhone imposta la sveglia dopo le ore di sonno scelte (all'inizio 8 h 30).

**Durante le prove tieni anche una sveglia normale nell'app Orologio.**

## Come funziona di notte

1. Alle 4:00 e alle 6:00 un'automazione di Comandi Rapidi avvia l'app iPhone in background.
2. L'app chiama il Watch, che calcola quando ti sei addormentato e risponde. La risposta riavvia l'app iPhone, anche se arriva dopo molti minuti.
3. L'app imposta la sveglia. Se dati più recenti spostano l'inizio del sonno, sposta anche la sveglia.

Se le automazioni non sono partite, per esempio perché l'iPhone era spento, apri l'app al mattino: chiama il Watch lei stessa.

Al mattino la schermata principale mostra la notte in pochi secondi. I movimenti arrivano dal Watch in un invio separato, dopo quello della sveglia, che non li aspetta mai: le alzate vengono dai passi, l'angolo del braccio è misurato, le girate sono una stima e il lato è scelto dall'app.

Quando ti alzi, il Watch manda il resoconto della notte: ore di sonno, alzate, girate (stima) e tratto più lungo da fermo. Dopo la sveglia bastano pochi passi. Prima della sveglia devi restare in piedi circa 15 minuti, così il bagno di notte non conta. L'avviso arriva quando watchOS risveglia l'app, di solito entro 15-30 minuti. Se fermi la sveglia con il suo tasto, l'iPhone chiama subito il Watch per accorciare l'attesa.

Le app possono essere chiuse su entrambi i dispositivi. L'icona sul quadrante invece è necessaria: senza, watchOS non dà all'app il tempo di lavorare.

Se la sveglia non è ancora a posto, l'avvio tra le 5:00 e le 8:00 usa un audio muto e ripete la chiamata ogni 15 minuti finché non lo è. È la riserva dell'avvio delle 4:00, che non lo usa.

## Compilare

A ogni push GitHub Actions esegue i test e crea `SleepAlarm.ipa` (scheda *Actions*, **SleepAlarm-ipa** in fondo alla pagina della build). Usalo solo se anche i test sono riusciti.

## Installare da Windows

Serve WatchBridge, che installa anche l'app del Watch. Il workflow *watchbridge* lo compila con le modifiche in `tools/watchbridge`. Con un Apple ID gratuito l'app va reinstallata ogni **7 giorni**.

## Preparare

1. iPhone: apri l'app e consenti le sveglie.
2. Watch: apri l'app, consenti il movimento e le notifiche, e metti l'icona sul quadrante, anche su quello usato di notte.
3. Comandi Rapidi: crea due automazioni, alle 4:00 e alle 6:00, con l'azione *Cerca la sveglia* ed *Esegui subito*.

Se manca qualcosa, la schermata principale lo dice. In *Dettagli* ci sono le prove e il registro (*Copia tutto*).

## Limiti noti

- L'inizio del sonno viene cercato solo tra le 20:00 e le 8:00.
- Se scegli meno di 7 ore di sonno la sveglia può mancare, perché il Watch viene chiamato la prima volta alle 4:00.
- Il tempo in carica non conta come sonno. Una ricarica breve può però sfuggire, se il Watch non viene controllato in quel momento: la batteria si conosce solo a passi del 5%.
- Un Watch tolto dalla carica e lasciato su una scrivania in uso può sembrare un polso che dorme, se poi lo metti meno di mezz'ora prima di dormire.
- Se entro un'ora e mezza dall'inizio del sonno ti alzi per più di 15 minuti, la notte ricomincia da quando torni a dormire. Lo stesso succede se entro 4 ore metti il Watch in carica per 45 minuti o più e poi lo rimetti.
- Un sonnellino serale di circa un'ora e mezza o più può essere preso per l'inizio della notte, se dopo non carichi il Watch.
- Le soglie in `OnsetDetector.swift` sono state confrontate con Salute solo su poche notti.
- Il resoconto non conosce le fasi del sonno né i momenti in cui eri sveglio ma fermo. Se ti alzi per più di 15 minuti e poi torni a letto, può arrivare prima del tempo: ne arriva uno solo per notte.
- Il battito viene raccolto solo per analisi: la sveglia non lo usa.
