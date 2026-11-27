# Requisiti

Specifica funzionale dell'app, come concordata.

## Obiettivo

Montare e smontare i dischi esterni dalla barra dei menu, in modo rapido, senza
aprire Utility Disco e **senza dover staccare e riattaccare la USB**.

Problema di partenza: capita di **espellere un disco per errore**; staccare e
riattaccare il cavo ogni volta è scomodo e rischioso (possibile corruzione dati
se il disco sta scrivendo, usura del connettore).

## Comportamento richiesto

1. **Icona nella barra dei menu.** Un clic apre un popover con l'elenco dei
   dischi esterni collegati.

2. **Per ogni disco, sulla stessa riga:**
   - simbolo del disco
   - nome del disco
   - spazio totale e spazio disponibile
   - bottone **Monta / Smonta**, con la dicitura che cambia in base allo stato
     attuale del volume (montato → "Smonta"; smontato → "Monta").

3. **Barra dello spazio occupato** sotto ogni riga, come indicatore visivo:
   - verde sotto il 70%
   - giallo tra il 71% e l'89%
   - rosso dal 90% in su
   (soglie modificabili; queste sono quelle di partenza)

4. **Aggiornamento dinamico in tempo reale.** L'app deve accorgersi da sola di:
   - nuovi dischi collegati
   - dischi scollegati
   - cambi di stato (montato / smontato)

5. **Rimontaggio di dischi espulsi dal Finder.** Se un disco è stato espulso dal
   Finder ma risulta ancora presente nell'elenco dei dischi collegati di Utility
   Disco, l'app deve poterlo rimontare senza ricollegare il cavo.

6. **Auto-nascondimento dell'icona.** Quando non c'è nessun disco esterno
   collegato, l'icona **sparisce** dalla barra dei menu, ma l'app **continua a
   lavorare in background**; appena si collega un disco, l'icona **ricompare da
   sola**.

7. **Chiusura totale.** In un angolo in basso del popover, un **tasto di
   spegnimento (power)** chiude del tutto l'app e ne interrompe il processo in
   background.

8. **Avvio al login.** Accanto al tasto power, una **casella spuntabile** per
   avviare l'app automaticamente al login (in background, senza finestre).

## Note sulla sicurezza (richieste dall'utente)

- L'app **non deve toccare i dati**: solo monta e smonta, niente formattazione,
  scrittura o cancellazione.
- Lo **"Smonta" dell'app** deve essere uno smontaggio *pulito e rimontabile*, non
  un'espulsione hardware: così si può sempre rimontare senza staccare il cavo.
