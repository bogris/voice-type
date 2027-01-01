# Voice Type Native 0.2.0 | Evaluare macOS

1 ianuarie 2027 · Apple M5 Pro, 48 GB · macOS 27.3.1 · Xcode 27.3

## Recomandare

Pentru o versiune instalată din surse, păstrăm implicit Whisper large-v3-turbo q8_0, cu procesare Metal. Modelul poate detecta limba fiecărui fragment. OpenAI cere o alegere explicită și o cheie proprie. Istoricul și recuperarea folosesc mereu transcriere locală. Nu există încă pachet public notarizat.

## Reviziile UX/UI

Claude Opus a evaluat aceeași grilă în trei etape. Prima evaluare s-a bazat pe cod și icon. Cele ulterioare au inclus capturi izolate cu date fictive. Scorurile exprimă aprecierea evaluatorului. Nu sunt rezultate ale unor sesiuni cu utilizatori.

| Domeniu | Inițial | Intermediar | Ferestre native |
|---|---:|---:|---:|
| Identitate și bara de meniu | 13 | 18 | 18 |
| Configurare și setări | 11 | 16 | 17 |
| Feedback în timpul dictării | 12 | 15 | 17 |
| Istoric și recuperare | 13 | 13 | 16 |
| Accesibilitate și încredere | 7 | 14 | 16 |
| **Total** | **56** | **76** | **84** |

Ultima evaluare a precedat protecția împotriva suprascrierii unui fișier de setări invalid, curățarea fișierelor de recuperare din sesiuni vechi la ștergerea întregului istoric, indicatorul cu material de sistem și remedierea ieșirii din proces. Aceste schimbări nu au primit un scor separat.

### De ce păreau vechi ferestrele

Prima iterație avea SwiftUI în interiorul unei ferestre AppKit, dar imita manual bara laterală cu un HStack, o lățime fixă și fundal propriu. Titlul din fereastră era repetat în conținut. Căutarea din History avea propriul câmp, buton de ștergere și separator.

Setările folosesc acum NavigationSplitView, formulare grupate, titlu și subtitlu de sistem. History folosește căutarea din toolbar. NSHostingController propagă titlul și toolbar-ul spre NSWindow. Indicatorul de dictare folosește NSGlassEffectView și culori dinamice. Capturile din ambele teme sunt ale unor ferestre inactive, deci accentul și materialul sunt atenuate.

Un al doilea detaliu a apărut la verificarea executabilului. Valoarea SDK din LC_BUILD_VERSION era 26.0 deși Xcode compila cu SDK 27.3. Scriptul de instalare transmite explicit SDK-ul curent linkerului și păstrează macOS 26.0 ca versiune minimă. Am observat același aspect al ferestrelor inactive înainte și după această schimbare de SDK. Diferența vizibilă a venit din înlocuirea navigării manuale cu componentele [recomandate de Apple](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass).

## Motoare locale

Pe acest Mac am verificat atât limbile acceptate cât și pachetele instalate, apoi am folosit două propoziții sintetizate cu Samantha și Ioana. Testul se poate repeta prin [compare-local.swift](../native/scripts/compare-local.swift).

| Motor | Engleză | Română |
|---|---|---|
| Whisper local, automat și limbă fixă | Toate cuvintele | Toate cuvintele cu diacritice |
| Apple SpeechTranscriber | Toate cuvintele și punctuație | Limba nu apare în lista suportată |
| Apple DictationTranscriber | Toate cuvintele fără punctuație | Disponibil pentru descărcare, pachet neinstalat |

Apple oferă [DictationTranscriber](https://developer.apple.com/documentation/speech/dictationtranscriber) cu modelele locale de dictare. Lista [supportedLocales](https://developer.apple.com/documentation/speech/dictationtranscriber/supportedlocales) poate include pachete care încă trebuie instalate. Un motor Apple ar putea simplifica instalarea pentru persoane care dictează într-o singură limbă. Pentru a decide dacă merită o opțiune în aplicație trebuie comparate cu acordul participanților vorbirea naturală în română, nume, limbaj tehnic, alternarea limbilor, punctuația și latența până la lipire. Nu am activat un motor Apple în aplicație.

Pentru [whisper.cpp 1.9.6](https://github.com/ggml-org/whisper.cpp/releases/tag/v1.9.6), am verificat și cinci transcrieri consecutive ale aceleiași propoziții englezești, cu aceeași configurație de test. Mediana a fost de aproximativ 0,89 s înainte și 0,91 s după actualizare. Alte compilări și simulatoare rulau în paralel. O singură frază și cinci probe nu susțin o concluzie de performanță.

## Verificarea aplicației instalate

Am instalat 0.2.0 cu certificatul existent. Verificarea semnăturii a trecut. Executabilul indică SDK 27.3 și versiunea minimă 26.0. După `voice-type-native restart`, launchd a raportat codul 75 prevăzut pentru relansare, fără o nouă eroare Metal. Noul proces a preluat blocarea de instanță, a instalat monitorizarea tastaturii și a încărcat modelul local. Accesibilitatea, microfonul, monitorizarea intrărilor și accesul la clipboard au rămas autorizate. Captura de ecran este dezactivată pe acest Mac pentru aplicația instalată și este necesară doar pentru marcaje.

## Limite înainte de publicare

Testele automate, raționamentul despre confidențialitate și capturile de ferestre sunt completate de verificări pe Mac-ul existent. Rămân de încercat instalarea cu permisiuni de la zero, dictarea umană până la lipire, sunetul unei ședințe, VoiceOver și o eroare reală OpenAI cu acord explicit. [Auditul testelor](test-review.md) detaliază aceste cazuri și prioritățile.
