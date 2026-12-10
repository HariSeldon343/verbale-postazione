Verbale della postazione 0.4.3

A che cosa serve

Si controllano le impostazioni di sicurezza di un PC Windows e, se serve,  
il sito e la posta di un dominio. Il controllo delle impostazioni è in  
sola lettura. Gli esiti si salvano in un verbale Word.

Lo strumento non invia dati a server propri. La ricerca degli aggiornamenti  
interroga il servizio Windows Update configurato sul PC. Il controllo del  
dominio usa interrogazioni DNS e richieste web. Per la visita della pagina  
iniziale si usa Microsoft Edge senza interfaccia e con un profilo nuovo.

Come si avvia

Serve Windows PowerShell 5.1, incluso in Windows. Lo strumento si avvia  
dalla cartella estratta senza installazione.

1. Si estrae il contenuto dello zip, per esempio con "Estrai tutto". Si  
   lasciano i file .cmd e gli script .ps1 nella stessa cartella.  
   Se si apre un file .cmd dallo zip non estratto, lo strumento non parte  
   e nella finestra del comando compare un messaggio che spiega che cosa  
   fare.  
2. Si fa doppio clic su "Verbale della postazione.cmd" per aprire la  
   finestra. All'apertura del file Windows può mostrare un avviso di  
   sicurezza.  
3. Se la finestra è aperta senza diritti di amministratore, per leggere  
   BitLocker e TPM si preme "Riapri come amministratore". Si conferma  
   la richiesta di Windows.  
4. A sinistra nella finestra si scelgono i controlli. Per esaminare sito  
   e posta si seleziona "Sito e posta di un dominio" e si scrive il  
   dominio. Per rilevare i cookie e i domini di terzi contattati si  
   lascia selezionata anche la visita del sito. Si preme "Avvia il  
   controllo".

La finestra mostra la fase in corso. La ricerca degli aggiornamenti può  
richiedere qualche minuto. La visita del sito dura circa mezzo minuto.

I quattro lanciatori

I file .cmd si aprono con un doppio clic dalla cartella estratta.

Verbale della postazione.cmd  
Apre la finestra da cui si scelgono i controlli.

Avvia verbale.cmd  
Esegue il controllo del PC da riga di comando.

Avvia verbale come amministratore.cmd  
Esegue il controllo del PC con i diritti necessari per leggere BitLocker  
e TPM. Si conferma la richiesta di Windows.

Avvia esame di sito e posta.cmd  
Esamina solo sito e posta di un dominio, con la visita del sito. Il  
dominio si scrive quando lo chiede la finestra del comando. Il verbale  
contiene solo i dati relativi al dominio.

I file .cmd avviano gli script con il parametro -ExecutionPolicy Bypass,  
che vale solo per quell'esecuzione. L'antivirus o le regole aziendali  
possono comunque impedire l'avvio.

Dove finiscono i verbali

La sottocartella "Verbali" contiene il verbale Word in formato .docx e  
il file .json con i dati. I pulsanti della finestra aprono il verbale e  
la sottocartella.

Come si leggono gli esiti

A fine controllo la finestra mostra il riepilogo e, per ogni controllo,  
una scheda con l'esito e i valori letti. Gli esiti sono "Regolare",  
"Da correggere", "Da verificare" e "Informazione". La voce "Da verificare"  
indica un dato che lo strumento non può stabilire da solo.

Se nella stessa sottocartella "Verbali" c'è il verbale precedente dello  
stesso PC, il nuovo verbale riporta le differenze. Il PC si riconosce da  
nome, numero di serie e modello. Per confrontare BitLocker e TPM si  
eseguono entrambi i controlli come amministratore.

Dopo gli esiti dei singoli controlli il verbale riporta i campi  
"Controllo eseguito da" e "Firma". Il giudizio di conformità  
spetta a chi firma.

Limiti

1. Senza diritti di amministratore la cifratura del disco resta  
   "Da verificare" e il TPM non si legge. La lettura di BitLocker e TPM  
   come amministratore è stata verificata su un solo PC con Windows 11  
   Home.  
2. Per il blocco dello schermo si legge la configurazione dell'account  
   che esegue il controllo. Il blocco dinamico con il telefono  
   resta escluso.  
3. Le soglie sono scelte dello strumento. La soglia è di 15 minuti per  
   il blocco dello schermo, 7 giorni per le definizioni antivirus,  
   14 giorni per l'ultima ricerca degli aggiornamenti e 30 giorni per  
   la scadenza del certificato del sito.  
4. Il controllo non verifica se Windows e i programmi installati sono  
   ancora supportati.  
5. Il controllo della posta non comprende DKIM. Per verificarlo serve il  
   selettore del servizio di posta.  
6. Si visita solo la pagina iniziale, senza accettare o rifiutare i cookie.  
   Per i cookie impostati al primo caricamento, prima di qualsiasi  
   scelta, si riportano solo nome, dominio e durata. Lo strumento non  
   legge la memoria locale del browser. Il riconoscimento dei domini  
   di terzi è approssimato. Il sito può comportarsi diversamente  
   quando lo visita una persona.  
7. Con un filtro HTTPS di un antivirus o di un proxy si legge il  
   certificato del filtro. Il verbale lo segnala se l'emittente è fra i  
   nomi noti allo strumento.  
8. La versione 0.4.3 è stata provata il 10 dicembre 2026 su un PC con  
   Windows 11 Home. Le versioni precedenti sono state provate il 7 e  
   l'8 dicembre 2026 su due PC con Windows 11 Home. Lo strumento non è  
   stato provato su Windows 10 né su Windows Pro.

Uso responsabile

Si usa lo strumento solo sui PC per i quali si è autorizzati a eseguire il  
controllo. Il verbale del PC contiene nome e numero di serie, nomi degli  
account e programmi installati.

Licenza

Lo strumento è gratuito. La licenza MIT ne consente l'uso, la copia,  
la modifica e la redistribuzione alle condizioni del file LICENSE.txt.  
Chi copia o redistribuisce lo strumento conserva l'avviso di  
copyright.  
Copyright (c) 2026 Antonio Silvestro Amodeo.
