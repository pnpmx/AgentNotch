import Foundation

/// Interface language, independent of the dictation locale.
/// Strings live in code rather than a String Catalog so the SwiftPM-built
/// bundle needs no compiled resources and the language can change at runtime.
enum UILanguage: String, CaseIterable, Identifiable {
    case system, en, es, it, fr, de, pt

    var id: String { rawValue }

    /// Native names, so a user can always find their own language.
    var nativeName: String {
        switch self {
        case .system: return tr("System default")
        case .en: return "English"
        case .es: return "Español"
        case .it: return "Italiano"
        case .fr: return "Français"
        case .de: return "Deutsch"
        case .pt: return "Português"
        }
    }

    static let defaultsKey = "uiLanguage"

    static var stored: UILanguage {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(UILanguage.init(rawValue:)) ?? .system
    }

    /// The concrete language used to render strings.
    var resolved: UILanguage {
        guard self == .system else { return self }
        for identifier in Locale.preferredLanguages {
            let code = String(identifier.prefix(2)).lowercased()
            if let language = UILanguage(rawValue: code), language != .system { return language }
        }
        return .en
    }
}

enum L10n {
    /// Set by the app model; tests may override it.
    static var current: UILanguage = UILanguage.stored.resolved

    /// English | Spanish | Italian | French | German | Portuguese, one string
    /// per line, with \\n for a line break. The regression suite checks that every
    /// language is there and that the format specifiers match. Plain text, parsed
    /// once: as a dictionary literal it took the compiler minutes to optimise.
    private static let strings = #"""
    %@ %@ limit at %d%% | Límite de %2$@ de %1$@ al %3$d%% | Limite %2$@ di %1$@ al %3$d%% | Limite %2$@ de %1$@ à %3$d %% | %1$@-Limit %2$@ bei %3$d %% | Limite de %2$@ do %1$@ em %3$d%%
    %@ %@ limit has reset | El límite de %2$@ de %1$@ se ha reiniciado | Il limite %2$@ di %1$@ è stato azzerato | La limite %2$@ de %1$@ est réinitialisée | %1$@-Limit %2$@ wurde zurückgesetzt | O limite de %2$@ do %1$@ foi reiniciado
    %@ %@ limit is available again | El límite de %2$@ de %1$@ vuelve a estar disponible | Il limite %2$@ di %1$@ è di nuovo disponibile | La limite %2$@ de %1$@ est de nouveau disponible | %1$@-Limit %2$@ ist wieder verfügbar | O limite de %2$@ do %1$@ está disponível de novo
    %@ background agents still working | %@ agentes en segundo plano siguen trabajando | %@ agenti in background ancora al lavoro | %@ agents en arrière-plan travaillent encore | %@ Hintergrundagenten arbeiten noch | %@ agentes em segundo plano ainda trabalhando
    %@ closed unexpectedly (code %d). Your message is above; you can send it again. | %@ se cerró de repente (código %d). Tu mensaje está arriba; puedes volver a enviarlo. | %@ si è chiuso all'improvviso (codice %d). Il messaggio è qui sopra: puoi inviarlo di nuovo. | %@ s’est fermé de façon inattendue (code %d). Votre message est ci-dessus ; vous pouvez le renvoyer. | %@ wurde unerwartet beendet (Code %d). Deine Nachricht steht oben; du kannst sie erneut senden. | %@ fechou inesperadamente (código %d). Sua mensagem está acima; você pode enviá-la de novo.
    %@ couldn't finish. | %@ no pudo terminar. | %@ non è riuscito a finire. | %@ n’a pas pu terminer. | %@ konnte nicht fertig werden. | %@ não conseguiu terminar.
    %@ didn't connect within a minute. Open it in Terminal to check that you're signed in, then try again. | %@ no se conectó en un minuto. Ábrelo en Terminal para comprobar que has iniciado sesión y vuelve a intentarlo. | %@ non si è connesso entro un minuto. Aprilo nel Terminale per verificare l'accesso, poi riprova. | %@ ne s’est pas connecté en une minute. Ouvrez-le dans le Terminal pour vérifier votre connexion, puis réessayez. | %@ hat sich nicht innerhalb einer Minute verbunden. Prüfe im Terminal, ob du angemeldet bist, und versuche es erneut. | %@ não se conectou em um minuto. Abra-o no Terminal para verificar se você entrou na conta e tente de novo.
    %@ didn't start the conversation. Try again. | %@ no inició la conversación. Vuelve a intentarlo. | %@ non ha avviato la conversazione. Riprova. | %@ n’a pas démarré la conversation. Réessayez. | %@ hat das Gespräch nicht gestartet. Versuche es erneut. | %@ não iniciou a conversa. Tente de novo.
    %@ effort | Esfuerzo de %@ | Impegno di %@ | Effort de %@ | %@: Aufwand | Esforço do %@
    %@ finished | %@ ha terminado | %@ ha finito | %@ a terminé | %@ ist fertig | %@ terminou
    %@ has a question | %@ tiene una pregunta | %@ ha una domanda | %@ a une question | %@ hat eine Frage | %@ tem uma pergunta
    %@ is waiting for you | %@ te está esperando | %@ ti sta aspettando | %@ vous attend | %@ wartet auf dich | %@ está esperando você
    %@ model for new sessions | Modelo de %@ para sesiones nuevas | Modello di %@ per le nuove sessioni | Modèle de %@ pour les nouvelles sessions | %@: Modell für neue Sitzungen | Modelo do %@ para novas sessões
    %@ needs your approval | %@ necesita tu aprobación | %@ ha bisogno della tua approvazione | %@ attend votre autorisation | %@ braucht deine Freigabe | %@ precisa da sua aprovação
    %@ stopped with an error | %@ se detuvo por un error | %@ si è fermato per un errore | %@ s’est arrêté sur une erreur | %@ wurde durch einen Fehler gestoppt | %@ parou com um erro
    %@ wants to change files | %@ quiere cambiar archivos | %@ vuole modificare dei file | %@ veut modifier des fichiers | %@ möchte Dateien ändern | %@ quer alterar arquivos
    %@ wants to run a command | %@ quiere ejecutar un comando | %@ vuole eseguire un comando | %@ veut exécuter une commande | %@ möchte einen Befehl ausführen | %@ quer executar um comando
    %@ wants to use %@ | %@ quiere usar %@ | %@ vuole usare %@ | %@ veut utiliser %@ | %@ möchte %@ verwenden | %@ quer usar %@
    %@ weekly | %@ semanal | %@ settimanale | %@ hebdo | %@ wöchentlich | %@ semanal
    %d d | %d d | %d g | %d j | %d T. | %d d
    %d d %d h | %d d %d h | %d g %d h | %d j %d h | %d T. %d Std. | %d d %d h
    %d h | %d h | %d h | %d h | %d Std. | %d h
    %d h %d min | %d h %d min | %d h %d min | %d h %d min | %d Std. %d Min. | %d h %d min
    %d min | %d min | %d min | %d min | %d Min. | %d min
    %d of %d | %d de %d | %d di %d | %d sur %d | %d von %d | %d de %d
    %d open in your terminal, but the notch can't follow them yet. | Hay %d abiertos en tu terminal, pero el notch aún no puede seguirlos. | %d aperti nel terminale, ma il notch non può ancora seguirli. | %d ouverts dans votre terminal, mais le notch ne peut pas encore les suivre. | %d in deinem Terminal geöffnet, aber die Notch kann ihnen noch nicht folgen. | %d abertos no seu terminal, mas o notch ainda não consegue acompanhá-los.
    %d s | %d s | %d s | %d s | %d s | %d s
    %d steps, last: %@ | %d pasos, el último: %@ | %d passaggi, l'ultimo: %@ | %d étapes, la dernière : %@ | %d Schritte, zuletzt: %@ | %d etapas, a última: %@
    %d working | %d trabajando | %d al lavoro | %d au travail | %d arbeiten | %d trabalhando
    1 background agent still working | 1 agente en segundo plano sigue trabajando | 1 agente in background ancora al lavoro | 1 agent en arrière-plan travaille encore | 1 Hintergrundagent arbeitet noch | 1 agente em segundo plano ainda trabalhando
    5 hours | 5 horas | 5 ore | 5 heures | 5 Stunden | 5 horas
    7 days | 7 días | 7 giorni | 7 jours | 7 Tage | 7 dias
    A transcription is already running. | Ya hay una transcripción activa. | C’è già una trascrizione attiva. | Une transcription est déjà en cours. | Es läuft bereits eine Transkription. | Já há uma transcrição ativa.
    Accessibility is on, but macOS isn't sharing the keyboard yet. Retrying… | Accesibilidad está activada, pero macOS aún no comparte el teclado. Reintentando… | Accessibilità è attiva, ma macOS non condivide ancora la tastiera. Nuovo tentativo… | L’accessibilité est activée, mais macOS ne partage pas encore le clavier. Nouvel essai… | Bedienungshilfen sind aktiv, aber macOS gibt die Tastatur noch nicht frei. Neuer Versuch… | A acessibilidade está ativa, mas o macOS ainda não compartilha o teclado. Tentando de novo…
    Adds AgentNotch to its settings. A backup is kept. | Añade AgentNotch a sus ajustes. Se guarda una copia. | Aggiunge AgentNotch alle sue impostazioni. Viene conservata una copia. | Ajoute AgentNotch à ses réglages. Une copie est conservée. | Trägt AgentNotch in die Einstellungen ein. Eine Sicherung bleibt erhalten. | Adiciona o AgentNotch aos ajustes dele. Uma cópia é guardada.
    After this it goes back to the terminal | Después vuelve al terminal | Dopo torna al terminale | Ensuite, elle retourne au terminal | Danach geht sie zurück ans Terminal | Depois disso, volta para o terminal
    Agent | Agente | Agente | Agent | Agent | Agente
    AgentNotch Settings | Ajustes de AgentNotch | Impostazioni di AgentNotch | Réglages d’AgentNotch | AgentNotch-Einstellungen | Ajustes do AgentNotch
    Agents | Agentes | Agenti | Agents | Agenten | Agentes
    Alerts | Avisos | Avvisi | Alertes | Hinweise | Avisos
    Allow | Permitir | Consenti | Autoriser | Erlauben | Permitir
    Allow once | Permitir una vez | Consenti una volta | Autoriser une fois | Einmal erlauben | Permitir uma vez
    Allow… | Permitir… | Consenti… | Autoriser… | Erlauben… | Permitir…
    Animations | Animaciones | Animazioni | Animations | Animationen | Animações
    Approvals from the terminal aren't available: %@ | Las aprobaciones del terminal no están disponibles: %@ | Le approvazioni dal terminale non sono disponibili: %@ | Les approbations du terminal ne sont pas disponibles : %@ | Freigaben aus dem Terminal sind nicht verfügbar: %@ | As aprovações do terminal não estão disponíveis: %@
    Ask anything, or choose a project folder first so the agent can work on your files. | Pregunta lo que quieras, o elige antes la carpeta de un proyecto para que el agente trabaje con tus archivos. | Chiedi quello che vuoi, oppure scegli prima la cartella di un progetto per far lavorare l'agente sui tuoi file. | Posez votre question, ou choisissez d’abord un dossier de projet pour que l’agent travaille sur vos fichiers. | Frag einfach, oder wähle zuerst einen Projektordner, damit der Agent mit deinen Dateien arbeiten kann. | Pergunte o que quiser, ou escolha antes a pasta de um projeto para o agente trabalhar nos seus arquivos.
    At this pace it runs out at %@ | A este ritmo se agota a las %@ | A questo ritmo finisce alle %@ | À ce rythme, il sera épuisé à %@ | Bei diesem Tempo ist es um %@ aufgebraucht | Neste ritmo, acaba às %@
    Back | Atrás | Indietro | Retour | Zurück | Voltar
    browsing %@ | navegando %@ | consulta %@ | consulte %@ | ruft %@ auf | navegando %@
    busiest day | día más productivo | giorno più produttivo | jour le plus productif | produktivster Tag | dia mais produtivo
    Can't find the Codex executable. | No encuentro el ejecutable de Codex. | Eseguibile di Codex non trovato. | Exécutable Codex introuvable. | Codex-Programm nicht gefunden. | Executável do Codex não encontrado.
    Cancel | Cancelar | Annulla | Annuler | Abbrechen | Cancelar
    Chat | Chat | Chat | Chat | Chat | Chat
    Chat with %@ | Chatear con %@ | Chatta con %@ | Discuter avec %@ | Mit %@ chatten | Conversar com %@
    Chat with the agents already installed on this Mac. They use your own account, and ask before changing anything. | Chatea con los agentes ya instalados en este Mac. Usan tu propia cuenta y preguntan antes de cambiar nada. | Chatta con gli agenti già installati su questo Mac. Usano il tuo account e chiedono prima di modificare qualcosa. | Discutez avec les agents déjà installés sur ce Mac. Ils utilisent votre compte et demandent avant toute modification. | Chatte mit den Agenten, die auf diesem Mac installiert sind. Sie nutzen dein eigenes Konto und fragen vor jeder Änderung. | Converse com os agentes já instalados neste Mac. Eles usam a sua conta e perguntam antes de mudar qualquer coisa.
    Chats | Chats | Chat | Chats | Chats | Chats
    Choose | Elegir | Scegli | Choisir | Auswählen | Escolher
    Choose a project folder… | Elegir la carpeta de un proyecto… | Scegli la cartella di un progetto… | Choisir un dossier de projet… | Projektordner auswählen… | Escolher a pasta de um projeto…
    Choose one or more | Elige una o varias | Scegli una o più opzioni | Choisissez une ou plusieurs options | Eine oder mehrere auswählen | Escolha uma ou mais
    Choose the folder for the new chat | Elige la carpeta del nuevo chat | Scegli la cartella per la nuova chat | Choisissez le dossier du nouveau chat | Wähle den Ordner für den neuen Chat | Escolha a pasta do novo chat
    Choose the folder the agent should work in | Elige la carpeta en la que trabajará el agente | Scegli la cartella in cui lavorerà l'agente | Choisissez le dossier dans lequel l’agent travaillera | Wähle den Ordner, in dem der Agent arbeiten soll | Escolha a pasta em que o agente vai trabalhar
    Claude already has a status line. I didn't overwrite it. | Claude ya tiene un status line. No lo he sobrescrito. | Claude ha già una status line. Non l’ho sovrascritta. | Claude a déjà une status line. Je ne l’ai pas remplacée. | Claude hat bereits eine Statuszeile. Sie wurde nicht überschrieben. | O Claude já tem uma status line. Não a sobrescrevi.
    Claude Code is connected. Sessions you start from now on appear here. | Claude Code está conectado. Las sesiones que inicies a partir de ahora aparecerán aquí. | Claude Code è collegato. Le sessioni che avvii da ora in poi appaiono qui. | Claude Code est connecté. Les sessions lancées à partir de maintenant apparaîtront ici. | Claude Code ist verbunden. Sitzungen, die du ab jetzt startest, erscheinen hier. | O Claude Code está conectado. As sessões iniciadas a partir de agora aparecem aqui.
    Claude: limits available after the first reply | Claude: límites disponibles después de la primera respuesta | Claude: limiti disponibili dopo la prima risposta | Claude : limites disponibles après la première réponse | Claude: Limits nach der ersten Antwort verfügbar | Claude: limites disponíveis após a primeira resposta
    Close | Cerrar | Chiudi | Fermer | Schließen | Fechar
    Code | Código | Codice | Code | Code | Código
    Codex already runs another notify program; it was not replaced. | Codex ya usa otro programa de notificación; no se ha reemplazado. | Codex usa già un altro programma di notifica; non è stato sostituito. | Codex utilise déjà un autre programme de notification ; il n’a pas été remplacé. | Codex nutzt bereits ein anderes Benachrichtigungsprogramm; es wurde nicht ersetzt. | O Codex já usa outro programa de notificação; ele não foi substituído.
    Codex closed the connection. | Codex cerró la conexión. | Codex ha chiuso la connessione. | Codex a fermé la connexion. | Codex hat die Verbindung geschlossen. | O Codex fechou a conexão.
    Codex has inline hooks. Move them to hooks.json before connecting controls. | Codex tiene hooks en config.toml. Muévelos a hooks.json antes de conectar los controles. | Codex ha hook in config.toml. Spostali in hooks.json prima di collegare i controlli. | Codex a des hooks dans config.toml. Déplacez-les dans hooks.json avant de connecter les commandes. | Codex hat Hooks in config.toml. Vor dem Verbinden nach hooks.json verschieben. | O Codex tem hooks em config.toml. Mova-os para hooks.json antes de conectar os controles.
    Codex is connected. In your next session, type /hooks and trust AgentNotch. | Codex está conectado. En tu próxima sesión, escribe /hooks y confía en AgentNotch. | Codex è collegato. Nella prossima sessione scrivi /hooks e autorizza AgentNotch. | Codex est connecté. Dans votre prochaine session, tapez /hooks et faites confiance à AgentNotch. | Codex ist verbunden. Gib in deiner nächsten Sitzung /hooks ein und vertraue AgentNotch. | O Codex está conectado. Na próxima sessão, digite /hooks e confie no AgentNotch.
    Codex rejected initialization. | Codex rechazó la inicialización. | Codex ha rifiutato l’inizializzazione. | Codex a refusé l’initialisation. | Codex hat die Initialisierung abgelehnt. | O Codex recusou a inicialização.
    Codex response too large. | Respuesta de Codex demasiado grande. | Risposta di Codex troppo grande. | Réponse de Codex trop volumineuse. | Antwort von Codex zu groß. | Resposta do Codex grande demais.
    Codex returned an error. | Codex devolvió un error. | Codex ha restituito un errore. | Codex a renvoyé une erreur. | Codex hat einen Fehler gemeldet. | O Codex retornou um erro.
    Codex took too long to respond. | Codex tardó demasiado en responder. | Codex ha impiegato troppo a rispondere. | Codex a mis trop de temps à répondre. | Codex hat zu lange nicht geantwortet. | O Codex demorou demais para responder.
    Connect | Conectar | Collega | Connecter | Verbinden | Conectar
    Connect %@ | Conectar %@ | Collega %@ | Connecter %@ | %@ verbinden | Conectar %@
    Connect Claude Code to see its limits. | Conecta Claude Code para ver sus límites. | Collega Claude Code per vedere i suoi limiti. | Connectez Claude Code pour voir ses limites. | Verbinde Claude Code, um seine Limits zu sehen. | Conecte o Claude Code para ver os limites dele.
    Connect your agents | Conecta tus agentes | Collega i tuoi agenti | Connectez vos agents | Verbinde deine Agenten | Conecte seus agentes
    Connected | Conectado | Collegato | Connecté | Verbunden | Conectado
    Connecting… | Conectando… | Connessione… | Connexion… | Verbinden… | Conectando…
    Continue here | Continuar aquí | Continua qui | Continuer ici | Hier fortsetzen | Continuar aqui
    Continue here in a separate chat. The agent keeps everything it knows, and your terminal session stays as it is. | Continúa aquí en un chat aparte. El agente conserva todo lo que sabe y tu sesión del terminal queda como está. | Continua qui in una chat separata. L'agente conserva tutto ciò che sa e la sessione nel terminale resta com'è. | Continuez ici dans un chat séparé. L’agent garde tout ce qu’il sait et votre session du terminal reste telle quelle. | Setze hier in einem eigenen Chat fort. Der Agent behält sein ganzes Wissen, und deine Terminalsitzung bleibt unverändert. | Continue aqui em um chat separado. O agente mantém tudo o que sabe e sua sessão do terminal fica como está.
    Continue in Claude | Continuar en Claude | Continua in Claude | Continuer dans Claude | In Claude fortsetzen | Continuar no Claude
    Continue in Codex | Continuar en Codex | Continua in Codex | Continuer dans Codex | In Codex fortsetzen | Continuar no Codex
    Continue this task in the project “%@” (%@).\n\nWhat I asked:\n%@\n\nWhere it got to:\n%@\n\nCheck the current state of the files, then carry on. | Continúa esta tarea en el proyecto «%@» (%@).\n\nLo que pedí:\n%@\n\nHasta dónde llegó:\n%@\n\nRevisa el estado actual de los archivos y sigue. | Continua questa attività nel progetto «%@» (%@).\n\nCosa ho chiesto:\n%@\n\nA che punto è arrivato:\n%@\n\nControlla lo stato attuale dei file e prosegui. | Poursuis cette tâche dans le projet « %@ » (%@).\n\nCe que j’ai demandé :\n%@\n\nOù en était le travail :\n%@\n\nVérifie l’état actuel des fichiers, puis continue. | Setze diese Aufgabe im Projekt „%@“ (%@) fort.\n\nMeine Anfrage:\n%@\n\nStand der Arbeit:\n%@\n\nPrüfe den aktuellen Stand der Dateien und mach weiter. | Continue esta tarefa no projeto “%@” (%@).\n\nO que pedi:\n%@\n\nAté onde chegou:\n%@\n\nVerifique o estado atual dos arquivos e continue.
    Continued from your terminal. The agent remembers everything; only the latest exchange is shown here. | Continúa desde tu terminal. El agente lo recuerda todo; aquí solo se muestra lo último. | Continua dal terminale. L'agente ricorda tutto; qui è mostrato solo l'ultimo scambio. | Suite de votre terminal. L’agent se souvient de tout ; seul le dernier échange est affiché ici. | Fortgesetzt aus deinem Terminal. Der Agent erinnert sich an alles; hier steht nur der letzte Austausch. | Continuação do seu terminal. O agente se lembra de tudo; aqui aparece só a última troca.
    Copied. | Copiado. | Copiato. | Copié. | Kopiert. | Copiado.
    Copied. Paste it in %@ to carry on there. | Copiado. Pégalo en %@ para seguir allí. | Copiato. Incollalo in %@ per proseguire lì. | Copié. Collez-le dans %@ pour continuer là-bas. | Kopiert. Füge es in %@ ein, um dort weiterzumachen. | Copiado. Cole no %@ para continuar lá.
    Copy | Copiar | Copia | Copier | Kopieren | Copiar
    Copy diagnostics | Copiar diagnóstico | Copia diagnostica | Copier le diagnostic | Diagnose kopieren | Copiar diagnóstico
    Copy reply | Copiar respuesta | Copia risposta | Copier la réponse | Antwort kopieren | Copiar resposta
    Couldn't change opening at login: %@ | No se pudo cambiar la apertura al iniciar sesión: %@ | Impossibile modificare l'apertura al login: %@ | Impossible de modifier l’ouverture à la connexion : %@ | Öffnen bei der Anmeldung konnte nicht geändert werden: %@ | Não foi possível mudar a abertura no início da sessão: %@
    Couldn't finish | No pudo terminar | Non completato | Inachevé | Nicht abgeschlossen | Não concluído
    Couldn't paste. The text is in the Voice tab. | No se pudo pegar. El texto está en la pestaña Voz. | Impossibile incollare. Il testo è nella scheda Voce. | Impossible de coller. Le texte est dans l’onglet Voix. | Einfügen nicht möglich. Der Text steht im Tab „Sprache“. | Não foi possível colar. O texto está na aba Voz.
    Couldn't prepare the microphone format. | No se pudo preparar el formato del micrófono. | Impossibile preparare il formato del microfono. | Impossible de préparer le format du micro. | Mikrofonformat konnte nicht vorbereitet werden. | Não foi possível preparar o formato do microfone.
    Couldn't read the agent's settings file. | No se pudo leer el archivo de ajustes del agente. | Impossibile leggere il file di impostazioni dell’agente. | Impossible de lire le fichier de réglages de l’agent. | Die Einstellungsdatei des Agenten konnte nicht gelesen werden. | Não foi possível ler o arquivo de ajustes do agente.
    Couldn't register launch at login. | No se pudo registrar el inicio automático. | Impossibile registrare l’avvio automatico. | Impossible d’activer le lancement automatique. | Autostart konnte nicht registriert werden. | Não foi possível registrar o início automático.
    Couldn't save the image. | No se pudo guardar la imagen. | Impossibile salvare l’immagine. | Impossible d’enregistrer l’image. | Bild konnte nicht gespeichert werden. | Não foi possível salvar a imagem.
    Couldn't save your chats: %@ | No se pudieron guardar tus chats: %@ | Impossibile salvare le chat: %@ | Impossible d’enregistrer vos chats : %@ | Deine Chats konnten nicht gesichert werden: %@ | Não foi possível salvar seus chats: %@
    Couldn't start Codex: %@ | No se pudo iniciar Codex: %@ | Impossibile avviare Codex: %@ | Impossible de lancer Codex : %@ | Codex konnte nicht gestartet werden: %@ | Não foi possível iniciar o Codex: %@
    Decide in the terminal instead | Decidir en el terminal | Decidi nel terminale | Décider dans le terminal | Stattdessen im Terminal entscheiden | Decidir no terminal
    Default | Por defecto | Predefinito | Par défaut | Standard | Padrão
    delegating: %@ | delegando: %@ | delega: %@ | délègue : %@ | delegiert: %@ | delegando: %@
    Delete | Eliminar | Elimina | Supprimer | Löschen | Apagar
    Delete “%@”? | ¿Eliminar «%@»? | Eliminare “%@”? | Supprimer « %@ » ? | „%@“ löschen? | Apagar “%@”?
    Delete… | Eliminar… | Elimina… | Supprimer… | Löschen… | Apagar…
    Deny | Denegar | Nega | Refuser | Ablehnen | Negar
    Dictation | Dictado | Dettatura | Dictée | Diktat | Ditado
    Dismiss | Descartar | Ignora | Ignorer | Ausblenden | Dispensar
    done | terminado | finito | terminé | fertig | concluído
    Drop here | Suelta aquí | Rilascia qui | Déposez ici | Hier ablegen | Solte aqui
    editing %@ | editando %@ | modifica %@ | modifie %@ | bearbeitet %@ | editando %@
    Enable Speech Recognition for Agent Notch. | Activa Reconocimiento de voz para Agent Notch. | Attiva Riconoscimento vocale per Agent Notch. | Activez la reconnaissance vocale pour Agent Notch. | Aktiviere die Spracherkennung für Agent Notch. | Ative o Reconhecimento de fala para o Agent Notch.
    Enable the microphone for Agent Notch in Privacy & Security. | Activa el micrófono para Agent Notch en Privacidad y seguridad. | Attiva il microfono per Agent Notch in Privacy e sicurezza. | Activez le micro pour Agent Notch dans Confidentialité et sécurité. | Aktiviere das Mikrofon für Agent Notch unter Datenschutz & Sicherheit. | Ative o microfone para o Agent Notch em Privacidade e Segurança.
    Extra high | Muy alto | Molto alto | Très élevé | Sehr hoch | Muito alto
    favourite model | modelo favorito | modello preferito | modèle préféré | Lieblingsmodell | modelo favorito
    File changes | Cambios en archivos | Modifiche ai file | Modifications de fichiers | Dateiänderungen | Alterações em arquivos
    Files it created in its own folder go to the Trash. | Los archivos que creó en su propia carpeta van a la Papelera. | I file creati nella sua cartella finiscono nel Cestino. | Les fichiers créés dans son propre dossier vont à la corbeille. | Dateien, die er in seinem eigenen Ordner angelegt hat, kommen in den Papierkorb. | Os arquivos que ele criou na própria pasta vão para o Lixo.
    Finished | Terminado | Finito | Terminé | Fertig | Concluído
    Full request | Solicitud completa | Richiesta completa | Demande complète | Vollständige Anfrage | Pedido completo
    General | General | Generali | Général | Allgemein | Geral
    Go to its terminal tab or desktop chat | Ir a su pestaña del terminal o a su chat de escritorio | Vai alla sua scheda del terminale o alla chat desktop | Aller à son onglet de terminal ou à son chat de bureau | Zum Terminal-Tab oder Desktop-Chat wechseln | Ir para a aba do terminal ou o chat no desktop
    Question | Pregunta | Domanda | Question | Frage | Pergunta
    Has reset | Ya se ha renovado | Già ripristinato | Déjà réinitialisé | Bereits zurückgesetzt | Já foi renovado
    High | Alto | Alto | Élevé | Hoch | Alto
    Hold Space | Mantén Space | Tieni premuto Space | Maintenez Space | Space gedrückt halten | Segure Space
    Hold Space and speak | Mantén pulsado Espacio y habla | Tieni premuto Spazio e parla | Maintenez Espace et parlez | Leertaste halten und sprechen | Segure Espaço e fale
    hours of agent work | horas de trabajo de agentes | ore di lavoro degli agenti | heures de travail des agents | Stunden Agentenarbeit | horas de trabalho dos agentes
    idle | inactiva | inattiva | inactive | inaktiv | inativa
    Idle | En reposo | Inattivo | Au repos | Ruhe | Em repouso
    In your terminal | En tu terminal | Nel tuo terminale | Dans votre terminal | In deinem Terminal | No seu terminal
    Install %@ and sign in from Terminal first. | Instala primero %@ e inicia sesión desde Terminal. | Installa prima %@ e accedi dal Terminale. | Installez d’abord %@ et connectez-vous depuis le Terminal. | Installiere zuerst %@ und melde dich im Terminal an. | Instale primeiro o %@ e entre na conta pelo Terminal.
    Install it, then come back here | Instálalo y vuelve aquí | Installalo, poi torna qui | Installez-le, puis revenez ici | Installiere es und komm dann zurück | Instale-o e volte aqui
    Interface language | Idioma de la interfaz | Lingua dell’interfaccia | Langue de l’interface | Sprache der Oberfläche | Idioma da interface
    Language you speak | Idioma en el que hablas | Lingua in cui parli | Langue que vous parlez | Sprache, die du sprichst | Idioma que você fala
    Language: %@ | Idioma: %@ | Lingua: %@ | Langue : %@ | Sprache: %@ | Idioma: %@
    Last session: %d%% of its memory used | Última sesión: %d%% de su memoria usada | Ultima sessione: usato il %d%% della memoria | Dernière session : %d%% de sa mémoire utilisée | Letzte Sitzung: %d%% des Gedächtnisses belegt | Última sessão: %d%% da memória usada
    Let AgentNotch notice when you hold Space | Deja que AgentNotch detecte cuándo mantienes Espacio | Consenti ad AgentNotch di rilevare quando tieni premuto Spazio | Laissez AgentNotch détecter l’appui sur Espace | Lass AgentNotch erkennen, wenn du die Leertaste hältst | Deixe o AgentNotch perceber quando você segura Espaço
    Let AgentNotch use the microphone | Deja que AgentNotch use el micrófono | Consenti ad AgentNotch di usare il microfono | Laissez AgentNotch utiliser le micro | Lass AgentNotch das Mikrofon verwenden | Deixe o AgentNotch usar o microfone
    Limits | Límites | Limiti | Limites | Limits | Limites
    lines written | líneas escritas | righe scritte | lignes écrites | geschriebene Zeilen | linhas escritas
    Listening… | Escuchando… | In ascolto… | Écoute… | Hört zu… | Ouvindo…
    Loading… | Cargando… | Caricamento… | Chargement… | Wird geladen… | Carregando…
    Low | Bajo | Basso | Faible | Niedrig | Baixo
    Made with AgentNotch · open source | Hecho con AgentNotch · código abierto | Creato con AgentNotch · open source | Créé avec AgentNotch · open source | Erstellt mit AgentNotch · Open Source | Feito com AgentNotch · código aberto
    Max | Máximo | Massimo | Maximum | Maximal | Máximo
    Medium | Medio | Medio | Moyen | Mittel | Médio
    Message %@ | Escribe a %@ | Scrivi a %@ | Écrire à %@ | Nachricht an %@ | Mensagem para %@
    Minimal | Mínimo | Minimo | Minimal | Minimal | Mínimo
    Move AgentNotch to Applications and open it from there first. | Mueve AgentNotch a Aplicaciones y ábrelo desde ahí primero. | Sposta prima AgentNotch in Applicazioni e aprilo da lì. | Déplacez d’abord AgentNotch dans Applications et ouvrez-le depuis ce dossier. | Bewege AgentNotch zuerst in den Ordner „Programme“ und öffne es dort. | Mova antes o AgentNotch para Aplicativos e abra-o de lá.
    My week with AI agents | Mi semana con agentes de IA | La mia settimana con gli agenti IA | Ma semaine avec des agents IA | Meine Woche mit KI-Agenten | Minha semana com agentes de IA
    Name | Nombre | Nome | Nom | Name | Nome
    Names it should know | Nombres que debe conocer | Nomi da conoscere | Noms à connaître | Namen, die es kennen soll | Nomes que deve conhecer
    Needs you | Te necesita | Serve il tuo aiuto | Besoin de vous | Braucht dich | Precisa de você
    Needs your approval | Necesita tu aprobación | Serve la tua approvazione | Attend votre accord | Braucht deine Freigabe | Precisa da sua aprovação
    New chat | Nuevo chat | Nuova chat | Nouveau chat | Neuer Chat | Novo chat
    New chat in another folder… | Nuevo chat en otra carpeta… | Nuova chat in un'altra cartella… | Nouveau chat dans un autre dossier… | Neuer Chat in anderem Ordner… | Novo chat em outra pasta…
    Next | Siguiente | Avanti | Suivant | Weiter | Próxima
    No finished tasks in the last seven days. They are counted once an agent is connected. | No hay tareas terminadas en los últimos siete días. Se cuentan cuando hay un agente conectado. | Nessuna attività finita negli ultimi sette giorni. Vengono contate quando un agente è collegato. | Aucune tâche terminée ces sept derniers jours. Elles sont comptées dès qu’un agent est connecté. | Keine erledigten Aufgaben in den letzten sieben Tagen. Gezählt wird, sobald ein Agent verbunden ist. | Nenhuma tarefa concluída nos últimos sete dias. Elas são contadas quando há um agente conectado.
    No project | Sin proyecto | Nessun progetto | Aucun projet | Kein Projekt | Sem projeto
    None | Ninguno | Nessuno | Aucun | Keiner | Nenhum
    Not installed | No instalado | Non installato | Non installé | Nicht installiert | Não instalado
    Not now | Ahora no | Non ora | Pas maintenant | Nicht jetzt | Agora não
    Nothing running | Nada en marcha | Niente in corso | Rien en cours | Nichts aktiv | Nada em andamento
    Nothing was heard. Hold Space and try again. | No se oyó nada. Mantén Espacio e inténtalo otra vez. | Non si è sentito nulla. Tieni premuto Spazio e riprova. | Rien n’a été entendu. Maintenez Espace et réessayez. | Es war nichts zu hören. Halte die Leertaste und versuche es erneut. | Nada foi ouvido. Segure Espaço e tente de novo.
    Notice when you hold Space | Detectar cuándo mantienes Espacio | Rilevare quando tieni premuto Spazio | Détecter l’appui sur Espace | Gedrückte Leertaste erkennen | Perceber quando você segura Espaço
    now | ahora | ora | à l’instant | jetzt | agora
    OK | OK | OK | OK | OK | OK
    on Claude | en Claude | su Claude | sur Claude | für Claude | no Claude
    Open | Abrir | Apri | Ouvrir | Öffnen | Abrir
    Open at login | Abrir al iniciar sesión | Apri al login | Ouvrir à l’ouverture de session | Beim Anmelden öffnen | Abrir ao iniciar sessão
    Open chats | Abrir chats | Apri le chat | Ouvrir les chats | Chats öffnen | Abrir chats
    Open terminal | Abrir terminal | Apri terminale | Ouvrir le terminal | Terminal öffnen | Abrir terminal
    Opened the app. The exact tab couldn't be found. | Se abrió la app. No se encontró la pestaña exacta. | App aperta. La scheda esatta non è stata trovata. | App ouverte. L’onglet exact est introuvable. | App geöffnet. Der genaue Tab wurde nicht gefunden. | O app foi aberto. A aba exata não foi encontrada.
    Or write your own answer | O escribe tu respuesta | Oppure scrivi la tua risposta | Ou écrivez votre réponse | Oder schreib deine eigene Antwort | Ou escreva sua resposta
    Partly connected. Connect again to finish. | Conectado en parte. Vuelve a conectar para terminar. | Collegato in parte. Collega di nuovo per completare. | Partiellement connecté. Reconnectez pour terminer. | Teilweise verbunden. Verbinde erneut, um es abzuschließen. | Conectado em parte. Conecte de novo para concluir.
    Pastes the path | Pega la ruta | Incolla il percorso | Colle le chemin | Fügt den Pfad ein | Cola o caminho
    Path copied. Paste it with Cmd+V. | Ruta copiada. Pégala con Cmd+V. | Percorso copiato. Incollalo con Cmd+V. | Chemin copié. Collez-le avec Cmd+V. | Pfad kopiert. Mit Cmd+V einfügen. | Caminho copiado. Cole com Cmd+V.
    Path pasted where you were typing. | Ruta pegada donde estabas escribiendo. | Percorso incollato dove stavi scrivendo. | Chemin collé là où vous écriviez. | Pfad dort eingefügt, wo du geschrieben hast. | Caminho colado onde você estava digitando.
    Play a sound | Reproducir un sonido | Riproduci un suono | Émettre un son | Ton abspielen | Tocar um som
    Preparing… | Preparando… | Preparazione… | Préparation… | Wird vorbereitet… | Preparando…
    Press Return after typing the text | Pulsar Intro después de escribir el texto | Premi Invio dopo aver scritto il testo | Appuyer sur Entrée après le texte | Nach dem Text Return drücken | Pressionar Return depois do texto
    Quit | Salir | Esci | Quitter | Beenden | Sair
    reading %@ | leyendo %@ | legge %@ | lit %@ | liest %@ | lendo %@
    Ready | Listo | Pronto | Prêt | Bereit | Pronto
    Refresh | Actualizar | Aggiorna | Actualiser | Aktualisieren | Atualizar
    Remove hesitations such as “um” | Quitar titubeos como «eh» | Rimuovi esitazioni come “ehm” | Retirer les hésitations comme « euh » | Verzögerungslaute wie „äh“ entfernen | Remover hesitações como “hã”
    Rename | Renombrar | Rinomina | Renommer | Umbenennen | Renomear
    Rename chat | Renombrar chat | Rinomina chat | Renommer le chat | Chat umbenennen | Renomear chat
    Rename… | Renombrar… | Rinomina… | Renommer… | Umbenennen… | Renomear…
    Reset time unknown | Renovación desconocida | Ripristino sconosciuto | Réinitialisation inconnue | Zeitpunkt unbekannt | Renovação desconhecida
    Resets in %@ | Se renueva en %@ | Si ripristina tra %@ | Réinitialisation dans %@ | Neu in %@ | Renova em %@
    Return sends, Shift + Return adds a line | Intro envía, Mayús + Intro añade una línea | Invio spedisce, Maiusc + Invio va a capo | Entrée envoie, Maj + Entrée ajoute une ligne | Return sendet, Umschalt + Return fügt eine Zeile ein | Return envia, Shift + Return adiciona uma linha
    running %@ | ejecutando %@ | esegue %@ | exécute %@ | führt %@ aus | executando %@
    Save image | Guardar imagen | Salva immagine | Enregistrer l’image | Bild speichern | Salvar imagem
    Saved to your Desktop. | Guardada en tu Escritorio. | Salvata sulla Scrivania. | Enregistrée sur votre bureau. | Auf deinem Schreibtisch gesichert. | Salva na sua Mesa.
    searching %@ | buscando %@ | cerca %@ | cherche %@ | sucht %@ | buscando %@
    Send | Enviar | Invia | Envoyer | Senden | Enviar
    Send Claude Code a message and its limits appear here. | Envía un mensaje a Claude Code y sus límites aparecerán aquí. | Invia un messaggio a Claude Code e i suoi limiti appariranno qui. | Envoyez un message à Claude Code et ses limites apparaîtront ici. | Schick Claude Code eine Nachricht, dann erscheinen seine Limits hier. | Envie uma mensagem ao Claude Code e os limites dele aparecem aqui.
    Separated by commas | Separados por comas | Separati da virgole | Séparés par des virgules | Durch Kommas getrennt | Separados por vírgulas
    Settings | Ajustes | Impostazioni | Réglages | Einstellungen | Ajustes
    Show %d more | Ver %d más | Mostra altri %d | Afficher %d de plus | %d weitere anzeigen | Mostrar mais %d
    Show in Finder | Mostrar en Finder | Mostra nel Finder | Afficher dans le Finder | Im Finder zeigen | Mostrar no Finder
    Show less | Ver menos | Mostra meno | Voir moins | Weniger anzeigen | Ver menos
    Show or hide the notch | Mostrar u ocultar el notch | Mostra o nascondi il notch | Afficher ou masquer le notch | Notch ein- oder ausblenden | Mostrar ou ocultar o notch
    Shows live activity, approvals and limits | Muestra actividad en vivo, aprobaciones y límites | Mostra attività in tempo reale, approvazioni e limiti | Affiche l’activité en direct, les approbations et les limites | Zeigt Live-Aktivität, Freigaben und Limits | Mostra atividade ao vivo, aprovações e limites
    Shows the last reply | Muestra la última respuesta | Mostra l'ultima risposta | Affiche la dernière réponse | Zeigt die letzte Antwort | Mostra a última resposta
    Shows when a turn ends, approvals and limits | Muestra cuándo termina un turno, aprobaciones y límites | Mostra quando finisce un turno, approvazioni e limiti | Affiche la fin des tours, les approbations et les limites | Zeigt das Ende eines Durchgangs, Freigaben und Limits | Mostra quando um turno termina, aprovações e limites
    Space ready | Space listo | Space pronto | Space prêt | Space bereit | Space pronto
    SpeechAnalyzer doesn't support %@ yet. | SpeechAnalyzer no soporta todavía %@. | SpeechAnalyzer non supporta ancora %@. | SpeechAnalyzer ne prend pas encore en charge %@. | SpeechAnalyzer unterstützt %@ noch nicht. | O SpeechAnalyzer ainda não suporta %@.
    SpeechAnalyzer isn't available on this Mac. | SpeechAnalyzer no está disponible en este Mac. | SpeechAnalyzer non è disponibile su questo Mac. | SpeechAnalyzer n’est pas disponible sur ce Mac. | SpeechAnalyzer ist auf diesem Mac nicht verfügbar. | O SpeechAnalyzer não está disponível neste Mac.
    Spend | Gasto | Spesa | Dépenses | Ausgaben | Gasto
    Start Claude Code or Codex in a terminal and it shows up here. | Inicia Claude Code o Codex en un terminal y aparecerá aquí. | Avvia Claude Code o Codex in un terminale e comparirà qui. | Lancez Claude Code ou Codex dans un terminal et il apparaîtra ici. | Starte Claude Code oder Codex in einem Terminal, dann erscheint es hier. | Inicie o Claude Code ou o Codex em um terminal e ele aparece aqui.
    Stop | Detener | Ferma | Arrêter | Stopp | Parar
    Stopped | Detenido | Fermato | Arrêté | Gestoppt | Parado
    stopped with an error | detenido por un error | fermato da un errore | arrêté sur une erreur | durch Fehler gestoppt | parado com erro
    Stopping… | Deteniendo… | Arresto… | Arrêt… | Wird gestoppt… | Parando…
    System default | Idioma del sistema | Lingua di sistema | Langue du système | Systemsprache | Idioma do sistema
    tasks finished | tareas terminadas | attività completate | tâches terminées | erledigte Aufgaben | tarefas concluídas
    That terminal isn't open any more. | Ese terminal ya no está abierto. | Quel terminale non è più aperto. | Ce terminal n’est plus ouvert. | Dieses Terminal ist nicht mehr geöffnet. | Esse terminal não está mais aberto.
    That value isn't supported. | Ese valor no es compatible. | Valore non supportato. | Cette valeur n’est pas prise en charge. | Dieser Wert wird nicht unterstützt. | Esse valor não é compatível.
    The agent didn't say what it wants to change. Decline, and ask it to show the changes first. | El agente no ha dicho qué quiere cambiar. Deniega y pídele que muestre antes los cambios. | L'agente non ha detto cosa vuole modificare. Nega e chiedigli di mostrare prima le modifiche. | L’agent n’a pas indiqué ce qu’il veut modifier. Refusez et demandez-lui de montrer d’abord les changements. | Der Agent hat nicht gesagt, was er ändern will. Lehne ab und bitte ihn, die Änderungen zuerst zu zeigen. | O agente não disse o que quer alterar. Negue e peça que ele mostre as alterações antes.
    The agent didn't say which command it wants to run. Decline, and ask it to show the command first. | El agente no ha dicho qué comando quiere ejecutar. Deniega y pídele que lo muestre antes. | L'agente non ha detto quale comando vuole eseguire. Nega e chiedigli di mostrarlo prima. | L’agent n’a pas indiqué la commande à exécuter. Refusez et demandez-lui de la montrer d’abord. | Der Agent hat nicht gesagt, welchen Befehl er ausführen will. Lehne ab und bitte ihn, ihn zuerst zu zeigen. | O agente não disse qual comando quer executar. Negue e peça que ele o mostre antes.
    The agent works in %@ and asks before changing anything. | El agente trabaja en %@ y pregunta antes de cambiar nada. | L'agente lavora in %@ e chiede prima di modificare qualcosa. | L’agent travaille dans %@ et demande avant toute modification. | Der Agent arbeitet in %@ und fragt vor jeder Änderung. | O agente trabalha em %@ e pergunta antes de mudar qualquer coisa.
    The message didn't reach the agent. Try again. | El mensaje no llegó al agente. Vuelve a intentarlo. | Il messaggio non è arrivato all'agente. Riprova. | Le message n’est pas parvenu à l’agent. Réessayez. | Die Nachricht hat den Agenten nicht erreicht. Versuche es erneut. | A mensagem não chegou ao agente. Tente de novo.
    The notch then shows what they are doing and lets you approve from here. | Así el notch muestra qué están haciendo y te permite aprobar desde aquí. | Così il notch mostra cosa stanno facendo e ti permette di approvare da qui. | Le notch montre alors ce qu’ils font et vous permet d’approuver d’ici. | Dann zeigt die Notch, was sie tun, und du kannst direkt hier freigeben. | Assim o notch mostra o que eles estão fazendo e permite aprovar daqui.
    The project folder no longer exists. | La carpeta del proyecto ya no existe. | La cartella del progetto non esiste più. | Le dossier du projet n’existe plus. | Der Projektordner existiert nicht mehr. | A pasta do projeto não existe mais.
    The response contains no valid JSON. | La respuesta no contiene JSON válido. | La risposta non contiene JSON valido. | La réponse ne contient pas de JSON valide. | Die Antwort enthält kein gültiges JSON. | A resposta não contém JSON válido.
    The response includes no usage limits. | La respuesta no incluye límites de uso. | La risposta non include limiti di utilizzo. | La réponse n’inclut aucune limite d’utilisation. | Die Antwort enthält keine Nutzungslimits. | A resposta não inclui limites de uso.
    The settings file changed while saving. Nothing was overwritten; try again. | El archivo de ajustes cambió mientras se guardaba. No se ha sobrescrito nada; vuelve a intentarlo. | Il file delle impostazioni è cambiato durante il salvataggio. Nulla è stato sovrascritto; riprova. | Le fichier de réglages a changé pendant l’enregistrement. Rien n’a été écrasé ; réessayez. | Die Einstellungsdatei hat sich beim Sichern geändert. Nichts wurde überschrieben; versuche es erneut. | O arquivo de ajustes mudou durante o salvamento. Nada foi sobrescrito; tente de novo.
    thinking… | pensando… | sta pensando… | réfléchit… | denkt nach… | pensando…
    This chat isn't tied to a project | Este chat no está ligado a un proyecto | Questa chat non è legata a un progetto | Ce chat n’est lié à aucun projet | Dieser Chat gehört zu keinem Projekt | Este chat não está ligado a um projeto
    This is only the beginning. Open the full request to see everything. | Esto es solo el principio. Abre la solicitud completa para verlo todo. | Questo è solo l'inizio. Apri la richiesta completa per vedere tutto. | Ce n’est que le début. Ouvrez la demande complète pour tout voir. | Das ist nur der Anfang. Öffne die vollständige Anfrage, um alles zu sehen. | Isto é só o começo. Abra o pedido completo para ver tudo.
    This message is too long. Keep it under 64 KB, or put the text in a file. | El mensaje es demasiado largo. No pases de 64 KB o pon el texto en un archivo. | Il messaggio è troppo lungo. Resta sotto i 64 KB o metti il testo in un file. | Ce message est trop long. Restez sous 64 Ko ou placez le texte dans un fichier. | Die Nachricht ist zu lang. Bleib unter 64 KB oder lege den Text in eine Datei. | A mensagem é longa demais. Fique abaixo de 64 KB ou coloque o texto em um arquivo.
    This request is too long to review here. Answer it in the terminal. | La solicitud es demasiado larga para revisarla aquí. Respóndela en el terminal. | La richiesta è troppo lunga per essere controllata qui. Rispondi nel terminale. | Cette demande est trop longue pour être vérifiée ici. Répondez-y dans le terminal. | Diese Anfrage ist zu lang, um sie hier zu prüfen. Beantworte sie im Terminal. | O pedido é longo demais para revisar aqui. Responda no terminal.
    This request is too long to review here. Decline, and ask for a smaller step. | La solicitud es demasiado larga para revisarla aquí. Deniega y pide un paso más pequeño. | La richiesta è troppo lunga per essere controllata qui. Nega e chiedi un passo più piccolo. | Cette demande est trop longue pour être vérifiée ici. Refusez et demandez une étape plus petite. | Diese Anfrage ist zu lang, um sie hier zu prüfen. Lehne ab und bitte um einen kleineren Schritt. | O pedido é longo demais para revisar aqui. Negue e peça um passo menor.
    Tool | Herramienta | Strumento | Outil | Werkzeug | Ferramenta
    top project | proyecto principal | progetto principale | projet principal | Top-Projekt | projeto principal
    Transcribing… | Transcribiendo… | Trascrizione… | Transcription… | Wird transkribiert… | Transcrevendo…
    Try again | Reintentar | Riprova | Réessayer | Erneut versuchen | Tentar de novo
    Turn on AgentNotch in System Settings → Privacy & Security → Accessibility. | Activa AgentNotch en Ajustes del Sistema → Privacidad y seguridad → Accesibilidad. | Attiva AgentNotch in Impostazioni di Sistema → Privacy e sicurezza → Accessibilità. | Activez AgentNotch dans Réglages Système → Confidentialité et sécurité → Accessibilité. | Aktiviere AgentNotch in Systemeinstellungen → Datenschutz & Sicherheit → Bedienungshilfen. | Ative o AgentNotch em Ajustes do Sistema → Privacidade e Segurança → Acessibilidade.
    Update | Actualizar | Aggiorna | Mettre à jour | Aktualisieren | Atualizar
    Update %@ | Actualizar %@ | Aggiorna %@ | Mettre à jour %@ | %@ aktualisieren | Atualizar %@
    Update the connection so the notch also notices when a turn is stopped or fails. | Actualiza la conexión para que el notch detecte también cuándo un turno se detiene o falla. | Aggiorna il collegamento così il notch si accorge anche dei turni interrotti o falliti. | Mettez à jour la connexion pour que le notch détecte aussi les tours arrêtés ou en échec. | Aktualisiere die Verbindung, damit die Notch auch gestoppte oder fehlgeschlagene Durchgänge bemerkt. | Atualize a conexão para o notch perceber também quando um turno é interrompido ou falha.
    Update to also notice turns that are stopped or fail | Actualiza para detectar también los turnos que se detienen o fallan | Aggiorna per rilevare anche i turni interrotti o falliti | Mettez à jour pour détecter aussi les tours arrêtés ou en échec | Aktualisieren, um auch gestoppte oder fehlgeschlagene Durchgänge zu bemerken | Atualize para perceber também turnos interrompidos ou com falha
    Updated %@ ago | Actualizado hace %@ | Aggiornato %@ fa | Mis à jour il y a %@ | Vor %@ aktualisiert | Atualizado há %@
    Updated just now | Actualizado ahora mismo | Aggiornato adesso | Mis à jour à l’instant | Gerade aktualisiert | Atualizado agora
    Use the microphone | Usar el micrófono | Usare il microfono | Utiliser le micro | Mikrofon verwenden | Usar o microfone
    using %@ | usando %@ | usa %@ | utilise %@ | nutzt %@ | usando %@
    Version | Versión | Versione | Version | Version | Versão
    Voice | Voz | Voce | Voix | Sprache | Voz
    Voice error | Error de voz | Errore vocale | Erreur vocale | Sprachfehler | Erro de voz
    waiting for you | te espera | ti aspetta | vous attend | wartet auf dich | esperando você
    Waiting for you in the terminal | Te esperan en el terminal | In attesa di te nel terminale | En attente de vous dans le terminal | Wartet im Terminal auf dich | Esperando por você no terminal
    Waiting for your decision | Espera tu decisión | In attesa della tua decisione | Attend votre décision | Wartet auf deine Entscheidung | Aguarda sua decisão
    What should we work on? | ¿En qué trabajamos? | Su cosa lavoriamo? | Sur quoi travaillons-nous ? | Woran arbeiten wir? | No que vamos trabalhar?
    When a limit reaches 80% or 95%, or resets | Cuando un límite llega al 80% o al 95%, o se renueva | Quando un limite arriva all'80% o al 95%, o si ripristina | Quand une limite atteint 80% ou 95%, ou se réinitialise | Wenn ein Limit 80% oder 95% erreicht oder zurückgesetzt wird | Quando um limite chega a 80% ou 95%, ou é renovado
    When an agent finishes or asks something | Cuando un agente termina o pregunta algo | Quando un agente finisce o chiede qualcosa | Quand un agent termine ou pose une question | Wenn ein Agent fertig ist oder etwas fragt | Quando um agente termina ou pergunta algo
    working | trabajando | al lavoro | en cours | arbeitet | trabalhando
    Working… | Trabajando… | Al lavoro… | En cours… | Arbeitet… | Trabalhando…
    Works in your terminal and code editor. Release it and the text is typed for you. | Funciona en tu terminal y tu editor de código. Suéltalo y el texto se escribe solo. | Funziona nel terminale e nell'editor di codice. Rilascialo e il testo viene scritto per te. | Fonctionne dans votre terminal et votre éditeur de code. Relâchez et le texte s’écrit tout seul. | Funktioniert im Terminal und im Code-Editor. Lass los, und der Text wird für dich getippt. | Funciona no terminal e no editor de código. Solte e o texto é digitado para você.
    You | Tú | Tu | Vous | Du | Você
    You switched apps, so nothing was pasted. The text is in the Voice tab. | Cambiaste de app, así que no se ha pegado nada. El texto está en la pestaña Voz. | Hai cambiato app, quindi non è stato incollato nulla. Il testo è nella scheda Voce. | Vous avez changé d’app, rien n’a donc été collé. Le texte est dans l’onglet Voix. | Du hast die App gewechselt, daher wurde nichts eingefügt. Der Text steht im Tab „Sprache“. | Você trocou de app, então nada foi colado. O texto está na aba Voz.
    Your agents can tell AgentNotch more | Tus agentes pueden contarle más a AgentNotch | I tuoi agenti possono dire di più ad AgentNotch | Vos agents peuvent en dire plus à AgentNotch | Deine Agenten können AgentNotch mehr mitteilen | Seus agentes podem contar mais ao AgentNotch
    Your project files are not touched. | Los archivos de tu proyecto no se tocan. | I file del tuo progetto non vengono toccati. | Les fichiers de votre projet ne sont pas touchés. | Deine Projektdateien bleiben unberührt. | Os arquivos do seu projeto não são alterados.
    Your voice is turned into text on this Mac. | Tu voz se convierte en texto en este Mac. | La tua voce viene trasformata in testo su questo Mac. | Votre voix est convertie en texte sur ce Mac. | Deine Stimme wird auf diesem Mac in Text umgewandelt. | Sua voz é transformada em texto neste Mac.
    Your week | Tu semana | La tua settimana | Votre semaine | Deine Woche | Sua semana
    """#

    static let languages = ["es", "it", "fr", "de", "pt"]

    static let table: [String: [String: String]] = {
        var table: [String: [String: String]] = [:]
        for line in strings.split(separator: "\n") {
            let cells = line.components(separatedBy: " | ").map { $0.replacingOccurrences(of: "\\n", with: "\n") }
            table[cells[0]] = Dictionary(zip(languages, cells.dropFirst()), uniquingKeysWith: { first, _ in first })
        }
        return table
    }()

    static func string(_ key: String, language: UILanguage = L10n.current) -> String {
        let language = language.resolved
        guard language != .en else { return key }
        return table[key]?[language.rawValue] ?? key
    }
}

/// Translate an English source string into the current interface language.
func tr(_ key: String, _ arguments: CVarArg...) -> String {
    let format = L10n.string(key)
    return arguments.isEmpty ? format : String(format: format, arguments: arguments)
}

extension UsageWindow {
    /// Labels are derived from stable ids so cached snapshots written in an
    /// older language still render in the current one.
    var displayLabel: String {
        let key = id.split(separator: "-").last.map(String.init) ?? ""
        switch key {
        case "five_hour", "fh": return tr("5 hours")
        case "seven_day", "sd": return tr("7 days")
        case "so": return "Opus · " + tr("7 days")
        case "sn": return "Sonnet · " + tr("7 days")
        case "spend_limit": return tr("Spend")
        default: break
        }
        switch durationMinutes {
        case 300: return tr("5 hours")
        case 10_080: return tr("7 days")
        default: break
        }
        if id.hasPrefix("codex-"), id.hasSuffix("-secondary") {
            return tr("%@ weekly", String(id.dropFirst("codex-".count).dropLast("-secondary".count)))
        }
        return label
    }
}
