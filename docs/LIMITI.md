# Limiti noti e casi particolari

## Dischi davvero "espulsi" a livello hardware

Se un box USB risponde all'espulsione **spegnendo** il disco, questo sparisce
*del tutto* dal sistema — non compare più nemmeno in Utility Disco. In quel caso
**nessun software** può rimontarlo: serve ricollegare il cavo. Drivy rimonta
tutto ciò che **resta elencato** nel sistema (il caso più comune).

## Volumi criptati (FileVault / APFS criptato)

Un volume criptato e bloccato richiede la **password** per essere montato. Drivy
avvia il montaggio ma lo sblocco con password non è automatizzato (ed è giusto
così). In caso di errore viene mostrato il messaggio di `diskutil`.

## Velocità I/O: per disco fisico, non per partizione

I contatori di lettura/scrittura sono del **disco fisico**. Se un disco ha più
volumi/partizioni, la velocità mostrata è **condivisa** tra di essi (il sistema
non la separa per partizione). Per un disco con un solo volume (es. il T7) è
precisa. Per i volumi **APFS** la velocità è quella del disco fisico sottostante.

La velocità riflette l'I/O reale verso il dispositivo: letture servite dalla
cache di sistema potrebbero non comparire (non toccano il disco).

## "Attività nella barra dei menu" e consumo

Se attivata, richiede il campionamento I/O **sempre attivo** (~1s), anche a
popover chiuso. È per questo **spenta di default**. A popover chiuso e toggle
spento, Drivy non campiona nulla.

## "Apri al login" e app non firmata con Developer ID

L'app è firmata **ad-hoc** in locale. `SMAppService` di solito accetta la
registrazione come login item, ma:
- attiva "Apri al login" **dopo** aver messo l'app nella sede definitiva
  (`/Applications`); se la sposti, il login item va ri-attivato;
- se macOS la rifiuta, aggiungila a mano in
  **Impostazioni di Sistema → Generali → Elementi login → +**.

## Chiusura quando l'icona è nascosta

Senza dischi esterni l'icona sparisce: in quel momento il tasto power non è
raggiungibile. Basta collegare un disco (l'icona ricompare) o terminare il
processo `Drivy` dal Monitoraggio Attività.

## Spazio libero su volume smontato

Non è leggibile finché il volume è smontato: si mostra solo la dimensione totale.
Dopo il montaggio compaiono spazio libero e barra colorata.

## Suono e notifica di smontaggio

- Il suono "Funk" segue il **volume/muto** del Mac: a volume zero o mutato non si
  sente (per questo c'è la notifica di fallback). Non dipende invece dagli effetti
  sonori di sistema né dal Non disturbare.
- La **notifica** di fallback richiede l'autorizzazione (chiesta al primo avvio).
  Se la neghi, resta solo il suono. La attivi/disattivi da **Opzioni → "Notifiche
  di smontaggio"**.
- Se il Mac è **mutato E in Non disturbare** insieme, nessun segnale "gentile" può
  passare: resta il colpo d'occhio sull'icona nella barra.
- Il feedback scatta solo sullo smontaggio **manuale** (riga, menu tasto destro,
  "Smonta tutti"), non quando un disco viene rimosso in altro modo.
- Su più dischi, **Funk suona solo se riescono tutti**; se anche uno resta su,
  parte **Basso** e si apre la finestra con l'elenco. Quindi "Funk = puoi staccare
  tutto" è una regola senza eccezioni.
- Le **app che occupano** un volume sono ricavate con `lsof`: elenca i processi
  con file aperti sul filesystem. Potrebbe non identificare tutto (processi di
  sistema o accessi già chiusi): in quel caso la finestra dice "occupato (nessuna
  app identificata)". Drivy **non forza mai** lo smontaggio: sta all'utente
  chiudere le app e premere Riprova.
