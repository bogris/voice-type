# Voice Type Native | Audit de teste și pregătire pentru lansare

1 ianuarie 2027 · MacBook Pro M5 Pro · macOS 27.3.1 · Xcode 27.3 · Swift 6.4.4

## Verdict

Aș păstra majoritatea testelor. Pentru o aplicație cu două ferestre, costul principal este integrarea dintre taste globale, sunet, inferență, clipboard, aplicația din prim-plan și recuperarea după o oprire. Defectele cu impact mare pot pierde text, îl pot lipi în altă aplicație sau pot păstra audio fără să fie evident. Exact aici merită teste de comportament.

În schimb, suita acordă mult mai multă atenție desenului decât experienței de dictare pe un Mac real. La revizia de pornire `d3ad5ae` erau 483 de declarații Swift Testing. Numărul de 490 a fost o etapă intermediară. Acum sunt 493 în 29 de fișiere. Cele 5 teste Python pentru selecția certificatului se rulează separat. Un test parametrizat poate verifica mai multe cazuri. O suită fără model poate ieși cu succes fără a efectua inferență.

## Ce a fost măsurat

Am inventariat toate fișierele de test Swift din `native/Tests`, am citit implementările și testele relevante pentru fiecare risc, am rulat suita cu modelul real și am inspectat raportul LLVM produs de `swift test --enable-code-coverage`. Procentele sunt linii executate din `Sources`, fără codul testelor. Un rând executat poate să nu fie verificat de nicio aserțiune. Executabilul CLI, biblioteca C precompilată, scripturile, iOS și sistemul de operare nu intră în aceste procente.

| Modul | Linii executate | Acoperire | Interpretare |
|---|---:|---:|---|
| VoiceTypeCore | 6702 / 7160 | 93,6% | Decizii, fișiere locale, recuperare și simulări de dispozitive |
| VoiceTypeImaging | 645 / 650 | 99,2% | Rezultate comparate cu imagini sintetice fixe |
| VoiceTypeWhisper | 168 / 227 | 74,0% | Adaptorul Swift, fără motorul C și fără măsurarea acurateții dictării |
| VoiceTypeMac | 207 / 5205 | 4,0% | Predominant procesarea audio și modelul setărilor |

Acoperirea inițială pentru VoiceTypeMac era 95 / 5141 de linii. Am inclus teste pentru schimbarea furnizorului și eșecul salvării setărilor de confidențialitate. Numărul mic rămas reflectă în parte regula corectă de a ține tastatura, microfonul, clipboardul și capturile reale în afara testelor automate.

Rularea finală cu instrumentare a trecut cu 483 de teste în Core, 9 pe Mac și un test de integrare Whisper. Memoria rezidentă maximă raportată de `/usr/bin/time -lp` a scăzut de la 6,09 GB la 1,24 GB între prima rulare instrumentată, cu șase modele și o eroare de temporizare, și cea finală. Aceste măsurători privesc procesul de testare. Nu estimează consumul aplicației în repaus. Durata compilării a variat mult pe această mașină.

## Ce merită păstrat

- **Înregistrare, concurență și recuperare.** În `DictationControllerTests`, `Phase3Tests` și `RecoveryTests` ceasurile controlate și dispozitivele simulate verifică ordinea operațiilor, blocajele, revenirea după suspendare și faptul că textul recuperat nu este lipit automat.
- **Clipboard și focus.** Cazurile din `ComponentTests` disting un paste ratat de unul posibil reușit. O încercare automată în plus poate dubla textul. Capturile parțiale, formatele diferite și schimbarea aplicației merită cazuri separate.
- **Compatibilitatea datelor.** Comparațiile octet cu octet din `PersistenceTests` protejează formatele Python, ordinea cheilor și fișierele existente. Am păstrat intacte exemplele originale.
- **Filtrele audio și text.** Testele de prag, repetiții și tăcere protejează împotriva halucinațiilor și a pierderii unor cuvinte scurte. Aceste cazuri nu măsoară calitatea recunoașterii vocilor.
- **Desen.** În total, 166 de teste din șase fișiere acoperă desenul, capturile, compoziția și lipirea marcajelor. Aproximativ o treime din suită. Testele pentru coordonate Retina, permisiuni, abandon și ordinea imaginilor au valoare chiar dacă funcția este opțională.

## Costuri și corecții

1. **Modelul era încărcat de șase ori în paralel.** Testul de tăcere se oprea înainte să cheme Whisper și dubla `PipelineTests.flatlineNeverReachesWhisper`. Al doilea test de tokenizare pretindea că versiunea externă trebuie să rămână diferită de cea corectă. Am păstrat rezultatul de referință și verificările de anulare într-un singur test de integrare cu model local, eliberat la final. Comanda `tokens` rămâne pentru comparații între tokenizatoare.
2. **Temporizările au eșuat sub încărcare și au trecut la rerulare.** Pregătirea semnalului nu mai intră în măsurarea anulării inițiale. Pentru anularea în mers, verificarea urmărește consultarea efectivă a callbackului din whisper.cpp. Latența trebuie măsurată separat pe hardware stabil. Am limitat și 18 așteptări de semafor fără termen la 10 secunde fiecare.
3. **Un proces se putea prăbuși după ultimul test verde.** O versiune intermediară cu un model static a reprodus o eroare la distrugerea dispozitivului Metal. Am găsit același `ggml_metal_rsets_free` în raportul de oprire al aplicației instalate. Modelul de test are acum o durată de viață locală. Aplicația scrie starea și logurile înainte de ieșirea directă a procesului. Verificarea trebuie să includă codul de ieșire și rapoartele de crash, pe lângă starea noului proces.
4. **Mock-ul WebSocket putea opri procesul.** O listă de evenimente epuizată și date base64 greșite produc acum o eroare verificabilă. Testele disting conexiunea indisponibilă, cheia lipsă și refuzul serviciului. Conexiunile externe nu sunt necesare pentru acest test.
5. **Ștergerea, retenția și fișierul de setări deteriorat** au acum verificări cu date temporare. Testele protejează copia etichetată, textul repetat, fișierele străine, recuperarea dintr-o sesiune anterioară și fișierul original când JSON-ul este invalid.

## Unde aș simplifica în continuare

- `ComponentTests.swift` adună 95 de teste pentru responsabilități foarte diferite. Aș muta fiecare suită lângă domeniul ei când se schimbă acel cod. Același principiu se aplică pentru `Phase3Tests.swift`.
- Cazurile care diferă doar printr-o valoare de prag sau geometrie pot deveni tabele parametrizate. Aș lăsa separate succesiunile de evenimente cu efecte diferite. Nu există un beneficiu măsurat din scăderea arbitrară a numărului.
- `AudioGateTests.flatlineMessagesExplainTheRecovery` verifică texte vechi despre restart. Aplicația actuală reconectează microfonul. Testul relevant urmărește acțiunea controllerului. Verificările pentru texte și loguri istorice pot fi eliminate după verificarea consumatorilor API.
- `MarkCaptureTests` și câteva teste de concurență încă folosesc pauze reale. Semnalele explicite de finalizare sunt preferabile pentru operații controlate de fake-uri. Aș păstra o probă reală pentru watchdog.
- Lipsesc teste cu date controlate pentru dezactivarea consimțământului chiar înainte de transport, restaurarea istoricului după o eroare de disc între două ștergeri și navigarea cu tastatura în ferestre. Ștergerea mai multor fișiere nu este tranzacțională.

## Cum se reproduce

Din folderul `native`, cu un model Whisper instalat și vocile macOS Samantha și Ioana disponibile, se pot rula comenzile de mai jos. Verificarea vocală este separată ca să nu impună pachete de voce testelor Swift.

```sh
swift build
swift test
swift test --enable-code-coverage
swift test --show-codecov-path
python3 scripts/test-build-signing.py
swift scripts/compare-local.swift .build/debug/voice-type-native
```

Scriptul vocal sintetizează temporar câte o propoziție în română și engleză. Whisper a redat toate cuvintele, inclusiv diacriticele, în modul automat și cu limba fixată. Pe acest Mac ambele motoare Apple au recunoscut cuvintele din fraza engleză. SpeechTranscriber a pus și punctuație. DictationTranscriber oferă româna ca descărcare, iar SpeechTranscriber nu o listează. Nu am instalat modele Apple și nu am folosit înregistrări personale. Două fraze nu permit o estimare a ratei de eroare în conversații.

## Verificări manuale înainte de distribuție

- Instalare într-un cont curat. Refuz și acord pentru fiecare permisiune obligatorie. Screen Recording trebuie să rămână opțional pentru dictare.
- Dictare reală în română, engleză și fraze mixte, apoi într-o aplicație nativă, un browser și un editor Electron. Verificare cu un câmp de parolă și cu schimbarea focusului înainte de lipire.
- F11 cu o singură aplicație și apoi cu sistemul, Bluetooth, schimbare dispozitiv, suspendare și reluare.
- VoiceOver, Reduce Motion, contrast sporit și ferestre la dimensiunea minimă. O captură inactivă nu testează focusul sau citirea etichetelor.
- Într-un profil temporar, întrerupere, recuperare și ștergere urmate de restart. Test de rețea controlat pentru OpenAI numai cu acord explicit și audio sintetic.
- Pachetul actual este pentru instalare din surse. Distribuția publică necesită o decizie separată de semnare și notarizare.
