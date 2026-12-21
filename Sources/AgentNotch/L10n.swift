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

    /// Keys are the English text. Every entry must provide es, it, fr, de and pt;
    /// the regression suite enforces this and matching format specifiers.
    static let table: [String: [String: String]] = [
        "%@ %@ limit at %d%%": ["es": "Límite de %2$@ de %1$@ al %3$d%%", "it": "Limite %2$@ di %1$@ al %3$d%%", "fr": "Limite %2$@ de %1$@ à %3$d %%", "de": "%1$@-Limit %2$@ bei %3$d %%", "pt": "Limite de %2$@ do %1$@ em %3$d%%"],
        "%@ %@ limit has reset": ["es": "El límite de %2$@ de %1$@ se ha reiniciado", "it": "Il limite %2$@ di %1$@ è stato azzerato", "fr": "La limite %2$@ de %1$@ est réinitialisée", "de": "%1$@-Limit %2$@ wurde zurückgesetzt", "pt": "O limite de %2$@ do %1$@ foi reiniciado"],
        "%@ %@ limit is available again": ["es": "El límite de %2$@ de %1$@ vuelve a estar disponible", "it": "Il limite %2$@ di %1$@ è di nuovo disponibile", "fr": "La limite %2$@ de %1$@ est de nouveau disponible", "de": "%1$@-Limit %2$@ ist wieder verfügbar", "pt": "O limite de %2$@ do %1$@ está disponível de novo"],
        "%@ background agents still working": ["es": "%@ agentes en segundo plano siguen trabajando", "it": "%@ agenti in background ancora al lavoro", "fr": "%@ agents en arrière-plan travaillent encore", "de": "%@ Hintergrundagenten arbeiten noch", "pt": "%@ agentes em segundo plano ainda trabalhando"],
        "%@ closed unexpectedly (code %d). Your message is above; you can send it again.": ["es": "%@ se cerró de repente (código %d). Tu mensaje está arriba; puedes volver a enviarlo.", "it": "%@ si è chiuso all'improvviso (codice %d). Il messaggio è qui sopra: puoi inviarlo di nuovo.", "fr": "%@ s’est fermé de façon inattendue (code %d). Votre message est ci-dessus ; vous pouvez le renvoyer.", "de": "%@ wurde unerwartet beendet (Code %d). Deine Nachricht steht oben; du kannst sie erneut senden.", "pt": "%@ fechou inesperadamente (código %d). Sua mensagem está acima; você pode enviá-la de novo."],
        "%@ couldn't finish.": ["es": "%@ no pudo terminar.", "it": "%@ non è riuscito a finire.", "fr": "%@ n’a pas pu terminer.", "de": "%@ konnte nicht fertig werden.", "pt": "%@ não conseguiu terminar."],
        "%@ didn't connect within a minute. Open it in Terminal to check that you're signed in, then try again.": ["es": "%@ no se conectó en un minuto. Ábrelo en Terminal para comprobar que has iniciado sesión y vuelve a intentarlo.", "it": "%@ non si è connesso entro un minuto. Aprilo nel Terminale per verificare l'accesso, poi riprova.", "fr": "%@ ne s’est pas connecté en une minute. Ouvrez-le dans le Terminal pour vérifier votre connexion, puis réessayez.", "de": "%@ hat sich nicht innerhalb einer Minute verbunden. Prüfe im Terminal, ob du angemeldet bist, und versuche es erneut.", "pt": "%@ não se conectou em um minuto. Abra-o no Terminal para verificar se você entrou na conta e tente de novo."],
        "%@ didn't start the conversation. Try again.": ["es": "%@ no inició la conversación. Vuelve a intentarlo.", "it": "%@ non ha avviato la conversazione. Riprova.", "fr": "%@ n’a pas démarré la conversation. Réessayez.", "de": "%@ hat das Gespräch nicht gestartet. Versuche es erneut.", "pt": "%@ não iniciou a conversa. Tente de novo."],
        "%@ effort": ["es": "Esfuerzo de %@", "it": "Impegno di %@", "fr": "Effort de %@", "de": "%@: Aufwand", "pt": "Esforço do %@"],
        "%@ finished": ["es": "%@ ha terminado", "it": "%@ ha finito", "fr": "%@ a terminé", "de": "%@ ist fertig", "pt": "%@ terminou"],
        "%@ has a question": ["es": "%@ tiene una pregunta", "it": "%@ ha una domanda", "fr": "%@ a une question", "de": "%@ hat eine Frage", "pt": "%@ tem uma pergunta"],
        "%@ is waiting for you": ["es": "%@ te está esperando", "it": "%@ ti sta aspettando", "fr": "%@ vous attend", "de": "%@ wartet auf dich", "pt": "%@ está esperando você"],
        "%@ model for new sessions": ["es": "Modelo de %@ para sesiones nuevas", "it": "Modello di %@ per le nuove sessioni", "fr": "Modèle de %@ pour les nouvelles sessions", "de": "%@: Modell für neue Sitzungen", "pt": "Modelo do %@ para novas sessões"],
        "%@ needs your approval": ["es": "%@ necesita tu aprobación", "it": "%@ ha bisogno della tua approvazione", "fr": "%@ attend votre autorisation", "de": "%@ braucht deine Freigabe", "pt": "%@ precisa da sua aprovação"],
        "%@ stopped with an error": ["es": "%@ se detuvo por un error", "it": "%@ si è fermato per un errore", "fr": "%@ s’est arrêté sur une erreur", "de": "%@ wurde durch einen Fehler gestoppt", "pt": "%@ parou com um erro"],
        "%@ wants to change files": ["es": "%@ quiere cambiar archivos", "it": "%@ vuole modificare dei file", "fr": "%@ veut modifier des fichiers", "de": "%@ möchte Dateien ändern", "pt": "%@ quer alterar arquivos"],
        "%@ wants to run a command": ["es": "%@ quiere ejecutar un comando", "it": "%@ vuole eseguire un comando", "fr": "%@ veut exécuter une commande", "de": "%@ möchte einen Befehl ausführen", "pt": "%@ quer executar um comando"],
        "%@ wants to use %@": ["es": "%@ quiere usar %@", "it": "%@ vuole usare %@", "fr": "%@ veut utiliser %@", "de": "%@ möchte %@ verwenden", "pt": "%@ quer usar %@"],
        "%@ weekly": ["es": "%@ semanal", "it": "%@ settimanale", "fr": "%@ hebdo", "de": "%@ wöchentlich", "pt": "%@ semanal"],
        "%d d": ["es": "%d d", "it": "%d g", "fr": "%d j", "de": "%d T.", "pt": "%d d"],
        "%d d %d h": ["es": "%d d %d h", "it": "%d g %d h", "fr": "%d j %d h", "de": "%d T. %d Std.", "pt": "%d d %d h"],
        "%d h": ["es": "%d h", "it": "%d h", "fr": "%d h", "de": "%d Std.", "pt": "%d h"],
        "%d h %d min": ["es": "%d h %d min", "it": "%d h %d min", "fr": "%d h %d min", "de": "%d Std. %d Min.", "pt": "%d h %d min"],
        "%d min": ["es": "%d min", "it": "%d min", "fr": "%d min", "de": "%d Min.", "pt": "%d min"],
        "%d of %d": ["es": "%d de %d", "it": "%d di %d", "fr": "%d sur %d", "de": "%d von %d", "pt": "%d de %d"],
        "%d open in your terminal, but the notch can't follow them yet.": ["es": "Hay %d abiertos en tu terminal, pero el notch aún no puede seguirlos.", "it": "%d aperti nel terminale, ma il notch non può ancora seguirli.", "fr": "%d ouverts dans votre terminal, mais le notch ne peut pas encore les suivre.", "de": "%d in deinem Terminal geöffnet, aber die Notch kann ihnen noch nicht folgen.", "pt": "%d abertos no seu terminal, mas o notch ainda não consegue acompanhá-los."],
        "%d s": ["es": "%d s", "it": "%d s", "fr": "%d s", "de": "%d s", "pt": "%d s"],
        "%d steps, last: %@": ["es": "%d pasos, el último: %@", "it": "%d passaggi, l'ultimo: %@", "fr": "%d étapes, la dernière : %@", "de": "%d Schritte, zuletzt: %@", "pt": "%d etapas, a última: %@"],
        "%d working": ["es": "%d trabajando", "it": "%d al lavoro", "fr": "%d au travail", "de": "%d arbeiten", "pt": "%d trabalhando"],
        "1 background agent still working": ["es": "1 agente en segundo plano sigue trabajando", "it": "1 agente in background ancora al lavoro", "fr": "1 agent en arrière-plan travaille encore", "de": "1 Hintergrundagent arbeitet noch", "pt": "1 agente em segundo plano ainda trabalhando"],
        "5 hours": ["es": "5 horas", "it": "5 ore", "fr": "5 heures", "de": "5 Stunden", "pt": "5 horas"],
        "7 days": ["es": "7 días", "it": "7 giorni", "fr": "7 jours", "de": "7 Tage", "pt": "7 dias"],
        "A transcription is already running.": ["es": "Ya hay una transcripción activa.", "it": "C’è già una trascrizione attiva.", "fr": "Une transcription est déjà en cours.", "de": "Es läuft bereits eine Transkription.", "pt": "Já há uma transcrição ativa."],
        "Accessibility is on, but macOS isn't sharing the keyboard yet. Retrying…": ["es": "Accesibilidad está activada, pero macOS aún no comparte el teclado. Reintentando…", "it": "Accessibilità è attiva, ma macOS non condivide ancora la tastiera. Nuovo tentativo…", "fr": "L’accessibilité est activée, mais macOS ne partage pas encore le clavier. Nouvel essai…", "de": "Bedienungshilfen sind aktiv, aber macOS gibt die Tastatur noch nicht frei. Neuer Versuch…", "pt": "A acessibilidade está ativa, mas o macOS ainda não compartilha o teclado. Tentando de novo…"],
        "Adds AgentNotch to its settings. A backup is kept.": ["es": "Añade AgentNotch a sus ajustes. Se guarda una copia.", "it": "Aggiunge AgentNotch alle sue impostazioni. Viene conservata una copia.", "fr": "Ajoute AgentNotch à ses réglages. Une copie est conservée.", "de": "Trägt AgentNotch in die Einstellungen ein. Eine Sicherung bleibt erhalten.", "pt": "Adiciona o AgentNotch aos ajustes dele. Uma cópia é guardada."],
        "After this it goes back to the terminal": ["es": "Después vuelve al terminal", "it": "Dopo torna al terminale", "fr": "Ensuite, elle retourne au terminal", "de": "Danach geht sie zurück ans Terminal", "pt": "Depois disso, volta para o terminal"],
        "Agent": ["es": "Agente", "it": "Agente", "fr": "Agent", "de": "Agent", "pt": "Agente"],
        "AgentNotch Settings": ["es": "Ajustes de AgentNotch", "it": "Impostazioni di AgentNotch", "fr": "Réglages d’AgentNotch", "de": "AgentNotch-Einstellungen", "pt": "Ajustes do AgentNotch"],
        "Agents": ["es": "Agentes", "it": "Agenti", "fr": "Agents", "de": "Agenten", "pt": "Agentes"],
        "Alerts": ["es": "Avisos", "it": "Avvisi", "fr": "Alertes", "de": "Hinweise", "pt": "Avisos"],
        "Allow": ["es": "Permitir", "it": "Consenti", "fr": "Autoriser", "de": "Erlauben", "pt": "Permitir"],
        "Allow once": ["es": "Permitir una vez", "it": "Consenti una volta", "fr": "Autoriser une fois", "de": "Einmal erlauben", "pt": "Permitir uma vez"],
        "Allow…": ["es": "Permitir…", "it": "Consenti…", "fr": "Autoriser…", "de": "Erlauben…", "pt": "Permitir…"],
        "Animations": ["es": "Animaciones", "it": "Animazioni", "fr": "Animations", "de": "Animationen", "pt": "Animações"],
        "Approvals from the terminal aren't available: %@": ["es": "Las aprobaciones del terminal no están disponibles: %@", "it": "Le approvazioni dal terminale non sono disponibili: %@", "fr": "Les approbations du terminal ne sont pas disponibles : %@", "de": "Freigaben aus dem Terminal sind nicht verfügbar: %@", "pt": "As aprovações do terminal não estão disponíveis: %@"],
        "Ask anything, or choose a project folder first so the agent can work on your files.": ["es": "Pregunta lo que quieras, o elige antes la carpeta de un proyecto para que el agente trabaje con tus archivos.", "it": "Chiedi quello che vuoi, oppure scegli prima la cartella di un progetto per far lavorare l'agente sui tuoi file.", "fr": "Posez votre question, ou choisissez d’abord un dossier de projet pour que l’agent travaille sur vos fichiers.", "de": "Frag einfach, oder wähle zuerst einen Projektordner, damit der Agent mit deinen Dateien arbeiten kann.", "pt": "Pergunte o que quiser, ou escolha antes a pasta de um projeto para o agente trabalhar nos seus arquivos."],
        "At this pace it runs out at %@": ["es": "A este ritmo se agota a las %@", "it": "A questo ritmo finisce alle %@", "fr": "À ce rythme, il sera épuisé à %@", "de": "Bei diesem Tempo ist es um %@ aufgebraucht", "pt": "Neste ritmo, acaba às %@"],
        "Back": ["es": "Atrás", "it": "Indietro", "fr": "Retour", "de": "Zurück", "pt": "Voltar"],
        "browsing %@": ["es": "navegando %@", "it": "consulta %@", "fr": "consulte %@", "de": "ruft %@ auf", "pt": "navegando %@"],
        "busiest day": ["es": "día más productivo", "it": "giorno più produttivo", "fr": "jour le plus productif", "de": "produktivster Tag", "pt": "dia mais produtivo"],
        "Can't find the Codex executable.": ["es": "No encuentro el ejecutable de Codex.", "it": "Eseguibile di Codex non trovato.", "fr": "Exécutable Codex introuvable.", "de": "Codex-Programm nicht gefunden.", "pt": "Executável do Codex não encontrado."],
        "Cancel": ["es": "Cancelar", "it": "Annulla", "fr": "Annuler", "de": "Abbrechen", "pt": "Cancelar"],
        "Chat": ["es": "Chat", "it": "Chat", "fr": "Chat", "de": "Chat", "pt": "Chat"],
        "Chat with %@": ["es": "Chatear con %@", "it": "Chatta con %@", "fr": "Discuter avec %@", "de": "Mit %@ chatten", "pt": "Conversar com %@"],
        "Chat with the agents already installed on this Mac. They use your own account, and ask before changing anything.": ["es": "Chatea con los agentes ya instalados en este Mac. Usan tu propia cuenta y preguntan antes de cambiar nada.", "it": "Chatta con gli agenti già installati su questo Mac. Usano il tuo account e chiedono prima di modificare qualcosa.", "fr": "Discutez avec les agents déjà installés sur ce Mac. Ils utilisent votre compte et demandent avant toute modification.", "de": "Chatte mit den Agenten, die auf diesem Mac installiert sind. Sie nutzen dein eigenes Konto und fragen vor jeder Änderung.", "pt": "Converse com os agentes já instalados neste Mac. Eles usam a sua conta e perguntam antes de mudar qualquer coisa."],
        "Chats": ["es": "Chats", "it": "Chat", "fr": "Chats", "de": "Chats", "pt": "Chats"],
        "Choose": ["es": "Elegir", "it": "Scegli", "fr": "Choisir", "de": "Auswählen", "pt": "Escolher"],
        "Choose a project folder…": ["es": "Elegir la carpeta de un proyecto…", "it": "Scegli la cartella di un progetto…", "fr": "Choisir un dossier de projet…", "de": "Projektordner auswählen…", "pt": "Escolher a pasta de um projeto…"],
        "Choose one or more": ["es": "Elige una o varias", "it": "Scegli una o più opzioni", "fr": "Choisissez une ou plusieurs options", "de": "Eine oder mehrere auswählen", "pt": "Escolha uma ou mais"],
        "Choose the folder for the new chat": ["es": "Elige la carpeta del nuevo chat", "it": "Scegli la cartella per la nuova chat", "fr": "Choisissez le dossier du nouveau chat", "de": "Wähle den Ordner für den neuen Chat", "pt": "Escolha a pasta do novo chat"],
        "Choose the folder the agent should work in": ["es": "Elige la carpeta en la que trabajará el agente", "it": "Scegli la cartella in cui lavorerà l'agente", "fr": "Choisissez le dossier dans lequel l’agent travaillera", "de": "Wähle den Ordner, in dem der Agent arbeiten soll", "pt": "Escolha a pasta em que o agente vai trabalhar"],
        "Claude already has a status line. I didn't overwrite it.": ["es": "Claude ya tiene un status line. No lo he sobrescrito.", "it": "Claude ha già una status line. Non l’ho sovrascritta.", "fr": "Claude a déjà une status line. Je ne l’ai pas remplacée.", "de": "Claude hat bereits eine Statuszeile. Sie wurde nicht überschrieben.", "pt": "O Claude já tem uma status line. Não a sobrescrevi."],
        "Claude Code is connected. Sessions you start from now on appear here.": ["es": "Claude Code está conectado. Las sesiones que inicies a partir de ahora aparecerán aquí.", "it": "Claude Code è collegato. Le sessioni che avvii da ora in poi appaiono qui.", "fr": "Claude Code est connecté. Les sessions lancées à partir de maintenant apparaîtront ici.", "de": "Claude Code ist verbunden. Sitzungen, die du ab jetzt startest, erscheinen hier.", "pt": "O Claude Code está conectado. As sessões iniciadas a partir de agora aparecem aqui."],
        "Claude: limits available after the first reply": ["es": "Claude: límites disponibles después de la primera respuesta", "it": "Claude: limiti disponibili dopo la prima risposta", "fr": "Claude : limites disponibles après la première réponse", "de": "Claude: Limits nach der ersten Antwort verfügbar", "pt": "Claude: limites disponíveis após a primeira resposta"],
        "Close": ["es": "Cerrar", "it": "Chiudi", "fr": "Fermer", "de": "Schließen", "pt": "Fechar"],
        "Code": ["es": "Código", "it": "Codice", "fr": "Code", "de": "Code", "pt": "Código"],
        "Codex already runs another notify program; it was not replaced.": ["es": "Codex ya usa otro programa de notificación; no se ha reemplazado.", "it": "Codex usa già un altro programma di notifica; non è stato sostituito.", "fr": "Codex utilise déjà un autre programme de notification ; il n’a pas été remplacé.", "de": "Codex nutzt bereits ein anderes Benachrichtigungsprogramm; es wurde nicht ersetzt.", "pt": "O Codex já usa outro programa de notificação; ele não foi substituído."],
        "Codex closed the connection.": ["es": "Codex cerró la conexión.", "it": "Codex ha chiuso la connessione.", "fr": "Codex a fermé la connexion.", "de": "Codex hat die Verbindung geschlossen.", "pt": "O Codex fechou a conexão."],
        "Codex has inline hooks. Move them to hooks.json before connecting controls.": ["es": "Codex tiene hooks en config.toml. Muévelos a hooks.json antes de conectar los controles.", "it": "Codex ha hook in config.toml. Spostali in hooks.json prima di collegare i controlli.", "fr": "Codex a des hooks dans config.toml. Déplacez-les dans hooks.json avant de connecter les commandes.", "de": "Codex hat Hooks in config.toml. Vor dem Verbinden nach hooks.json verschieben.", "pt": "O Codex tem hooks em config.toml. Mova-os para hooks.json antes de conectar os controles."],
        "Codex is connected. In your next session, type /hooks and trust AgentNotch.": ["es": "Codex está conectado. En tu próxima sesión, escribe /hooks y confía en AgentNotch.", "it": "Codex è collegato. Nella prossima sessione scrivi /hooks e autorizza AgentNotch.", "fr": "Codex est connecté. Dans votre prochaine session, tapez /hooks et faites confiance à AgentNotch.", "de": "Codex ist verbunden. Gib in deiner nächsten Sitzung /hooks ein und vertraue AgentNotch.", "pt": "O Codex está conectado. Na próxima sessão, digite /hooks e confie no AgentNotch."],
        "Codex rejected initialization.": ["es": "Codex rechazó la inicialización.", "it": "Codex ha rifiutato l’inizializzazione.", "fr": "Codex a refusé l’initialisation.", "de": "Codex hat die Initialisierung abgelehnt.", "pt": "O Codex recusou a inicialização."],
        "Codex response too large.": ["es": "Respuesta de Codex demasiado grande.", "it": "Risposta di Codex troppo grande.", "fr": "Réponse de Codex trop volumineuse.", "de": "Antwort von Codex zu groß.", "pt": "Resposta do Codex grande demais."],
        "Codex returned an error.": ["es": "Codex devolvió un error.", "it": "Codex ha restituito un errore.", "fr": "Codex a renvoyé une erreur.", "de": "Codex hat einen Fehler gemeldet.", "pt": "O Codex retornou um erro."],
        "Codex took too long to respond.": ["es": "Codex tardó demasiado en responder.", "it": "Codex ha impiegato troppo a rispondere.", "fr": "Codex a mis trop de temps à répondre.", "de": "Codex hat zu lange nicht geantwortet.", "pt": "O Codex demorou demais para responder."],
        "Connect": ["es": "Conectar", "it": "Collega", "fr": "Connecter", "de": "Verbinden", "pt": "Conectar"],
        "Connect %@": ["es": "Conectar %@", "it": "Collega %@", "fr": "Connecter %@", "de": "%@ verbinden", "pt": "Conectar %@"],
        "Connect Claude Code to see its limits.": ["es": "Conecta Claude Code para ver sus límites.", "it": "Collega Claude Code per vedere i suoi limiti.", "fr": "Connectez Claude Code pour voir ses limites.", "de": "Verbinde Claude Code, um seine Limits zu sehen.", "pt": "Conecte o Claude Code para ver os limites dele."],
        "Connect your agents": ["es": "Conecta tus agentes", "it": "Collega i tuoi agenti", "fr": "Connectez vos agents", "de": "Verbinde deine Agenten", "pt": "Conecte seus agentes"],
        "Connected": ["es": "Conectado", "it": "Collegato", "fr": "Connecté", "de": "Verbunden", "pt": "Conectado"],
        "Connecting…": ["es": "Conectando…", "it": "Connessione…", "fr": "Connexion…", "de": "Verbinden…", "pt": "Conectando…"],
        "Continue here": ["es": "Continuar aquí", "it": "Continua qui", "fr": "Continuer ici", "de": "Hier fortsetzen", "pt": "Continuar aqui"],
        "Continue here in a separate chat. The agent keeps everything it knows, and your terminal session stays as it is.": ["es": "Continúa aquí en un chat aparte. El agente conserva todo lo que sabe y tu sesión del terminal queda como está.", "it": "Continua qui in una chat separata. L'agente conserva tutto ciò che sa e la sessione nel terminale resta com'è.", "fr": "Continuez ici dans un chat séparé. L’agent garde tout ce qu’il sait et votre session du terminal reste telle quelle.", "de": "Setze hier in einem eigenen Chat fort. Der Agent behält sein ganzes Wissen, und deine Terminalsitzung bleibt unverändert.", "pt": "Continue aqui em um chat separado. O agente mantém tudo o que sabe e sua sessão do terminal fica como está."],
        "Continue in Claude": ["es": "Continuar en Claude", "it": "Continua in Claude", "fr": "Continuer dans Claude", "de": "In Claude fortsetzen", "pt": "Continuar no Claude"],
        "Continue in Codex": ["es": "Continuar en Codex", "it": "Continua in Codex", "fr": "Continuer dans Codex", "de": "In Codex fortsetzen", "pt": "Continuar no Codex"],
        "Continue this task in the project “%@” (%@).\n\nWhat I asked:\n%@\n\nWhere it got to:\n%@\n\nCheck the current state of the files, then carry on.": ["es": "Continúa esta tarea en el proyecto «%@» (%@).\n\nLo que pedí:\n%@\n\nHasta dónde llegó:\n%@\n\nRevisa el estado actual de los archivos y sigue.", "it": "Continua questa attività nel progetto «%@» (%@).\n\nCosa ho chiesto:\n%@\n\nA che punto è arrivato:\n%@\n\nControlla lo stato attuale dei file e prosegui.", "fr": "Poursuis cette tâche dans le projet « %@ » (%@).\n\nCe que j’ai demandé :\n%@\n\nOù en était le travail :\n%@\n\nVérifie l’état actuel des fichiers, puis continue.", "de": "Setze diese Aufgabe im Projekt „%@“ (%@) fort.\n\nMeine Anfrage:\n%@\n\nStand der Arbeit:\n%@\n\nPrüfe den aktuellen Stand der Dateien und mach weiter.", "pt": "Continue esta tarefa no projeto “%@” (%@).\n\nO que pedi:\n%@\n\nAté onde chegou:\n%@\n\nVerifique o estado atual dos arquivos e continue."],
        "Continued from your terminal. The agent remembers everything; only the latest exchange is shown here.": ["es": "Continúa desde tu terminal. El agente lo recuerda todo; aquí solo se muestra lo último.", "it": "Continua dal terminale. L'agente ricorda tutto; qui è mostrato solo l'ultimo scambio.", "fr": "Suite de votre terminal. L’agent se souvient de tout ; seul le dernier échange est affiché ici.", "de": "Fortgesetzt aus deinem Terminal. Der Agent erinnert sich an alles; hier steht nur der letzte Austausch.", "pt": "Continuação do seu terminal. O agente se lembra de tudo; aqui aparece só a última troca."],
        "Copied.": ["es": "Copiado.", "it": "Copiato.", "fr": "Copié.", "de": "Kopiert.", "pt": "Copiado."],
        "Copied. Paste it in %@ to carry on there.": ["es": "Copiado. Pégalo en %@ para seguir allí.", "it": "Copiato. Incollalo in %@ per proseguire lì.", "fr": "Copié. Collez-le dans %@ pour continuer là-bas.", "de": "Kopiert. Füge es in %@ ein, um dort weiterzumachen.", "pt": "Copiado. Cole no %@ para continuar lá."],
        "Copy": ["es": "Copiar", "it": "Copia", "fr": "Copier", "de": "Kopieren", "pt": "Copiar"],
        "Copy diagnostics": ["es": "Copiar diagnóstico", "it": "Copia diagnostica", "fr": "Copier le diagnostic", "de": "Diagnose kopieren", "pt": "Copiar diagnóstico"],
        "Copy reply": ["es": "Copiar respuesta", "it": "Copia risposta", "fr": "Copier la réponse", "de": "Antwort kopieren", "pt": "Copiar resposta"],
        "Couldn't change opening at login: %@": ["es": "No se pudo cambiar la apertura al iniciar sesión: %@", "it": "Impossibile modificare l'apertura al login: %@", "fr": "Impossible de modifier l’ouverture à la connexion : %@", "de": "Öffnen bei der Anmeldung konnte nicht geändert werden: %@", "pt": "Não foi possível mudar a abertura no início da sessão: %@"],
        "Couldn't finish": ["es": "No pudo terminar", "it": "Non completato", "fr": "Inachevé", "de": "Nicht abgeschlossen", "pt": "Não concluído"],
        "Couldn't paste. The text is in the Voice tab.": ["es": "No se pudo pegar. El texto está en la pestaña Voz.", "it": "Impossibile incollare. Il testo è nella scheda Voce.", "fr": "Impossible de coller. Le texte est dans l’onglet Voix.", "de": "Einfügen nicht möglich. Der Text steht im Tab „Sprache“.", "pt": "Não foi possível colar. O texto está na aba Voz."],
        "Couldn't prepare the microphone format.": ["es": "No se pudo preparar el formato del micrófono.", "it": "Impossibile preparare il formato del microfono.", "fr": "Impossible de préparer le format du micro.", "de": "Mikrofonformat konnte nicht vorbereitet werden.", "pt": "Não foi possível preparar o formato do microfone."],
        "Couldn't read the agent's settings file.": ["es": "No se pudo leer el archivo de ajustes del agente.", "it": "Impossibile leggere il file di impostazioni dell’agente.", "fr": "Impossible de lire le fichier de réglages de l’agent.", "de": "Die Einstellungsdatei des Agenten konnte nicht gelesen werden.", "pt": "Não foi possível ler o arquivo de ajustes do agente."],
        "Couldn't register launch at login.": ["es": "No se pudo registrar el inicio automático.", "it": "Impossibile registrare l’avvio automatico.", "fr": "Impossible d’activer le lancement automatique.", "de": "Autostart konnte nicht registriert werden.", "pt": "Não foi possível registrar o início automático."],
        "Couldn't save the image.": ["es": "No se pudo guardar la imagen.", "it": "Impossibile salvare l’immagine.", "fr": "Impossible d’enregistrer l’image.", "de": "Bild konnte nicht gespeichert werden.", "pt": "Não foi possível salvar a imagem."],
        "Couldn't save your chats: %@": ["es": "No se pudieron guardar tus chats: %@", "it": "Impossibile salvare le chat: %@", "fr": "Impossible d’enregistrer vos chats : %@", "de": "Deine Chats konnten nicht gesichert werden: %@", "pt": "Não foi possível salvar seus chats: %@"],
        "Couldn't start Codex: %@": ["es": "No se pudo iniciar Codex: %@", "it": "Impossibile avviare Codex: %@", "fr": "Impossible de lancer Codex : %@", "de": "Codex konnte nicht gestartet werden: %@", "pt": "Não foi possível iniciar o Codex: %@"],
        "Decide in the terminal instead": ["es": "Decidir en el terminal", "it": "Decidi nel terminale", "fr": "Décider dans le terminal", "de": "Stattdessen im Terminal entscheiden", "pt": "Decidir no terminal"],
        "Default": ["es": "Por defecto", "it": "Predefinito", "fr": "Par défaut", "de": "Standard", "pt": "Padrão"],
        "delegating: %@": ["es": "delegando: %@", "it": "delega: %@", "fr": "délègue : %@", "de": "delegiert: %@", "pt": "delegando: %@"],
        "Delete": ["es": "Eliminar", "it": "Elimina", "fr": "Supprimer", "de": "Löschen", "pt": "Apagar"],
        "Delete “%@”?": ["es": "¿Eliminar «%@»?", "it": "Eliminare “%@”?", "fr": "Supprimer « %@ » ?", "de": "„%@“ löschen?", "pt": "Apagar “%@”?"],
        "Delete…": ["es": "Eliminar…", "it": "Elimina…", "fr": "Supprimer…", "de": "Löschen…", "pt": "Apagar…"],
        "Deny": ["es": "Denegar", "it": "Nega", "fr": "Refuser", "de": "Ablehnen", "pt": "Negar"],
        "Dictation": ["es": "Dictado", "it": "Dettatura", "fr": "Dictée", "de": "Diktat", "pt": "Ditado"],
        "Dismiss": ["es": "Descartar", "it": "Ignora", "fr": "Ignorer", "de": "Ausblenden", "pt": "Dispensar"],
        "done": ["es": "terminado", "it": "finito", "fr": "terminé", "de": "fertig", "pt": "concluído"],
        "Drop here": ["es": "Suelta aquí", "it": "Rilascia qui", "fr": "Déposez ici", "de": "Hier ablegen", "pt": "Solte aqui"],
        "editing %@": ["es": "editando %@", "it": "modifica %@", "fr": "modifie %@", "de": "bearbeitet %@", "pt": "editando %@"],
        "Enable Speech Recognition for Agent Notch.": ["es": "Activa Reconocimiento de voz para Agent Notch.", "it": "Attiva Riconoscimento vocale per Agent Notch.", "fr": "Activez la reconnaissance vocale pour Agent Notch.", "de": "Aktiviere die Spracherkennung für Agent Notch.", "pt": "Ative o Reconhecimento de fala para o Agent Notch."],
        "Enable the microphone for Agent Notch in Privacy & Security.": ["es": "Activa el micrófono para Agent Notch en Privacidad y seguridad.", "it": "Attiva il microfono per Agent Notch in Privacy e sicurezza.", "fr": "Activez le micro pour Agent Notch dans Confidentialité et sécurité.", "de": "Aktiviere das Mikrofon für Agent Notch unter Datenschutz & Sicherheit.", "pt": "Ative o microfone para o Agent Notch em Privacidade e Segurança."],
        "Extra high": ["es": "Muy alto", "it": "Molto alto", "fr": "Très élevé", "de": "Sehr hoch", "pt": "Muito alto"],
        "favourite model": ["es": "modelo favorito", "it": "modello preferito", "fr": "modèle préféré", "de": "Lieblingsmodell", "pt": "modelo favorito"],
        "File changes": ["es": "Cambios en archivos", "it": "Modifiche ai file", "fr": "Modifications de fichiers", "de": "Dateiänderungen", "pt": "Alterações em arquivos"],
        "Files it created in its own folder go to the Trash.": ["es": "Los archivos que creó en su propia carpeta van a la Papelera.", "it": "I file creati nella sua cartella finiscono nel Cestino.", "fr": "Les fichiers créés dans son propre dossier vont à la corbeille.", "de": "Dateien, die er in seinem eigenen Ordner angelegt hat, kommen in den Papierkorb.", "pt": "Os arquivos que ele criou na própria pasta vão para o Lixo."],
        "Finished": ["es": "Terminado", "it": "Finito", "fr": "Terminé", "de": "Fertig", "pt": "Concluído"],
        "Full request": ["es": "Solicitud completa", "it": "Richiesta completa", "fr": "Demande complète", "de": "Vollständige Anfrage", "pt": "Pedido completo"],
        "General": ["es": "General", "it": "Generali", "fr": "Général", "de": "Allgemein", "pt": "Geral"],
        "Go to its terminal tab or desktop chat": ["es": "Ir a su pestaña del terminal o a su chat de escritorio", "it": "Vai alla sua scheda del terminale o alla chat desktop", "fr": "Aller à son onglet de terminal ou à son chat de bureau", "de": "Zum Terminal-Tab oder Desktop-Chat wechseln", "pt": "Ir para a aba do terminal ou o chat no desktop"],
        "Question": ["es": "Pregunta", "it": "Domanda", "fr": "Question", "de": "Frage", "pt": "Pergunta"],
        "Has reset": ["es": "Ya se ha renovado", "it": "Già ripristinato", "fr": "Déjà réinitialisé", "de": "Bereits zurückgesetzt", "pt": "Já foi renovado"],
        "High": ["es": "Alto", "it": "Alto", "fr": "Élevé", "de": "Hoch", "pt": "Alto"],
        "Hold Space": ["es": "Mantén Space", "it": "Tieni premuto Space", "fr": "Maintenez Space", "de": "Space gedrückt halten", "pt": "Segure Space"],
        "Hold Space and speak": ["es": "Mantén pulsado Espacio y habla", "it": "Tieni premuto Spazio e parla", "fr": "Maintenez Espace et parlez", "de": "Leertaste halten und sprechen", "pt": "Segure Espaço e fale"],
        "hours of agent work": ["es": "horas de trabajo de agentes", "it": "ore di lavoro degli agenti", "fr": "heures de travail des agents", "de": "Stunden Agentenarbeit", "pt": "horas de trabalho dos agentes"],
        "idle": ["es": "inactiva", "it": "inattiva", "fr": "inactive", "de": "inaktiv", "pt": "inativa"],
        "Idle": ["es": "En reposo", "it": "Inattivo", "fr": "Au repos", "de": "Ruhe", "pt": "Em repouso"],
        "In your terminal": ["es": "En tu terminal", "it": "Nel tuo terminale", "fr": "Dans votre terminal", "de": "In deinem Terminal", "pt": "No seu terminal"],
        "Install %@ and sign in from Terminal first.": ["es": "Instala primero %@ e inicia sesión desde Terminal.", "it": "Installa prima %@ e accedi dal Terminale.", "fr": "Installez d’abord %@ et connectez-vous depuis le Terminal.", "de": "Installiere zuerst %@ und melde dich im Terminal an.", "pt": "Instale primeiro o %@ e entre na conta pelo Terminal."],
        "Install it, then come back here": ["es": "Instálalo y vuelve aquí", "it": "Installalo, poi torna qui", "fr": "Installez-le, puis revenez ici", "de": "Installiere es und komm dann zurück", "pt": "Instale-o e volte aqui"],
        "Interface language": ["es": "Idioma de la interfaz", "it": "Lingua dell’interfaccia", "fr": "Langue de l’interface", "de": "Sprache der Oberfläche", "pt": "Idioma da interface"],
        "Language you speak": ["es": "Idioma en el que hablas", "it": "Lingua in cui parli", "fr": "Langue que vous parlez", "de": "Sprache, die du sprichst", "pt": "Idioma que você fala"],
        "Language: %@": ["es": "Idioma: %@", "it": "Lingua: %@", "fr": "Langue : %@", "de": "Sprache: %@", "pt": "Idioma: %@"],
        "Last session: %d%% of its memory used": ["es": "Última sesión: %d%% de su memoria usada", "it": "Ultima sessione: usato il %d%% della memoria", "fr": "Dernière session : %d%% de sa mémoire utilisée", "de": "Letzte Sitzung: %d%% des Gedächtnisses belegt", "pt": "Última sessão: %d%% da memória usada"],
        "Let AgentNotch notice when you hold Space": ["es": "Deja que AgentNotch detecte cuándo mantienes Espacio", "it": "Consenti ad AgentNotch di rilevare quando tieni premuto Spazio", "fr": "Laissez AgentNotch détecter l’appui sur Espace", "de": "Lass AgentNotch erkennen, wenn du die Leertaste hältst", "pt": "Deixe o AgentNotch perceber quando você segura Espaço"],
        "Let AgentNotch use the microphone": ["es": "Deja que AgentNotch use el micrófono", "it": "Consenti ad AgentNotch di usare il microfono", "fr": "Laissez AgentNotch utiliser le micro", "de": "Lass AgentNotch das Mikrofon verwenden", "pt": "Deixe o AgentNotch usar o microfone"],
        "Limits": ["es": "Límites", "it": "Limiti", "fr": "Limites", "de": "Limits", "pt": "Limites"],
        "lines written": ["es": "líneas escritas", "it": "righe scritte", "fr": "lignes écrites", "de": "geschriebene Zeilen", "pt": "linhas escritas"],
        "Listening…": ["es": "Escuchando…", "it": "In ascolto…", "fr": "Écoute…", "de": "Hört zu…", "pt": "Ouvindo…"],
        "Loading…": ["es": "Cargando…", "it": "Caricamento…", "fr": "Chargement…", "de": "Wird geladen…", "pt": "Carregando…"],
        "Low": ["es": "Bajo", "it": "Basso", "fr": "Faible", "de": "Niedrig", "pt": "Baixo"],
        "Made with AgentNotch · open source": ["es": "Hecho con AgentNotch · código abierto", "it": "Creato con AgentNotch · open source", "fr": "Créé avec AgentNotch · open source", "de": "Erstellt mit AgentNotch · Open Source", "pt": "Feito com AgentNotch · código aberto"],
        "Max": ["es": "Máximo", "it": "Massimo", "fr": "Maximum", "de": "Maximal", "pt": "Máximo"],
        "Medium": ["es": "Medio", "it": "Medio", "fr": "Moyen", "de": "Mittel", "pt": "Médio"],
        "Message %@": ["es": "Escribe a %@", "it": "Scrivi a %@", "fr": "Écrire à %@", "de": "Nachricht an %@", "pt": "Mensagem para %@"],
        "Minimal": ["es": "Mínimo", "it": "Minimo", "fr": "Minimal", "de": "Minimal", "pt": "Mínimo"],
        "Move AgentNotch to Applications and open it from there first.": ["es": "Mueve AgentNotch a Aplicaciones y ábrelo desde ahí primero.", "it": "Sposta prima AgentNotch in Applicazioni e aprilo da lì.", "fr": "Déplacez d’abord AgentNotch dans Applications et ouvrez-le depuis ce dossier.", "de": "Bewege AgentNotch zuerst in den Ordner „Programme“ und öffne es dort.", "pt": "Mova antes o AgentNotch para Aplicativos e abra-o de lá."],
        "My week with AI agents": ["es": "Mi semana con agentes de IA", "it": "La mia settimana con gli agenti IA", "fr": "Ma semaine avec des agents IA", "de": "Meine Woche mit KI-Agenten", "pt": "Minha semana com agentes de IA"],
        "Name": ["es": "Nombre", "it": "Nome", "fr": "Nom", "de": "Name", "pt": "Nome"],
        "Names it should know": ["es": "Nombres que debe conocer", "it": "Nomi da conoscere", "fr": "Noms à connaître", "de": "Namen, die es kennen soll", "pt": "Nomes que deve conhecer"],
        "Needs you": ["es": "Te necesita", "it": "Serve il tuo aiuto", "fr": "Besoin de vous", "de": "Braucht dich", "pt": "Precisa de você"],
        "Needs your approval": ["es": "Necesita tu aprobación", "it": "Serve la tua approvazione", "fr": "Attend votre accord", "de": "Braucht deine Freigabe", "pt": "Precisa da sua aprovação"],
        "New chat": ["es": "Nuevo chat", "it": "Nuova chat", "fr": "Nouveau chat", "de": "Neuer Chat", "pt": "Novo chat"],
        "New chat in another folder…": ["es": "Nuevo chat en otra carpeta…", "it": "Nuova chat in un'altra cartella…", "fr": "Nouveau chat dans un autre dossier…", "de": "Neuer Chat in anderem Ordner…", "pt": "Novo chat em outra pasta…"],
        "Next": ["es": "Siguiente", "it": "Avanti", "fr": "Suivant", "de": "Weiter", "pt": "Próxima"],
        "No finished tasks in the last seven days. They are counted once an agent is connected.": ["es": "No hay tareas terminadas en los últimos siete días. Se cuentan cuando hay un agente conectado.", "it": "Nessuna attività finita negli ultimi sette giorni. Vengono contate quando un agente è collegato.", "fr": "Aucune tâche terminée ces sept derniers jours. Elles sont comptées dès qu’un agent est connecté.", "de": "Keine erledigten Aufgaben in den letzten sieben Tagen. Gezählt wird, sobald ein Agent verbunden ist.", "pt": "Nenhuma tarefa concluída nos últimos sete dias. Elas são contadas quando há um agente conectado."],
        "No project": ["es": "Sin proyecto", "it": "Nessun progetto", "fr": "Aucun projet", "de": "Kein Projekt", "pt": "Sem projeto"],
        "None": ["es": "Ninguno", "it": "Nessuno", "fr": "Aucun", "de": "Keiner", "pt": "Nenhum"],
        "Not installed": ["es": "No instalado", "it": "Non installato", "fr": "Non installé", "de": "Nicht installiert", "pt": "Não instalado"],
        "Not now": ["es": "Ahora no", "it": "Non ora", "fr": "Pas maintenant", "de": "Nicht jetzt", "pt": "Agora não"],
        "Nothing running": ["es": "Nada en marcha", "it": "Niente in corso", "fr": "Rien en cours", "de": "Nichts aktiv", "pt": "Nada em andamento"],
        "Nothing was heard. Hold Space and try again.": ["es": "No se oyó nada. Mantén Espacio e inténtalo otra vez.", "it": "Non si è sentito nulla. Tieni premuto Spazio e riprova.", "fr": "Rien n’a été entendu. Maintenez Espace et réessayez.", "de": "Es war nichts zu hören. Halte die Leertaste und versuche es erneut.", "pt": "Nada foi ouvido. Segure Espaço e tente de novo."],
        "Notice when you hold Space": ["es": "Detectar cuándo mantienes Espacio", "it": "Rilevare quando tieni premuto Spazio", "fr": "Détecter l’appui sur Espace", "de": "Gedrückte Leertaste erkennen", "pt": "Perceber quando você segura Espaço"],
        "now": ["es": "ahora", "it": "ora", "fr": "à l’instant", "de": "jetzt", "pt": "agora"],
        "OK": ["es": "OK", "it": "OK", "fr": "OK", "de": "OK", "pt": "OK"],
        "on Claude": ["es": "en Claude", "it": "su Claude", "fr": "sur Claude", "de": "für Claude", "pt": "no Claude"],
        "Open": ["es": "Abrir", "it": "Apri", "fr": "Ouvrir", "de": "Öffnen", "pt": "Abrir"],
        "Open at login": ["es": "Abrir al iniciar sesión", "it": "Apri al login", "fr": "Ouvrir à l’ouverture de session", "de": "Beim Anmelden öffnen", "pt": "Abrir ao iniciar sessão"],
        "Open chats": ["es": "Abrir chats", "it": "Apri le chat", "fr": "Ouvrir les chats", "de": "Chats öffnen", "pt": "Abrir chats"],
        "Open terminal": ["es": "Abrir terminal", "it": "Apri terminale", "fr": "Ouvrir le terminal", "de": "Terminal öffnen", "pt": "Abrir terminal"],
        "Opened the app. The exact tab couldn't be found.": ["es": "Se abrió la app. No se encontró la pestaña exacta.", "it": "App aperta. La scheda esatta non è stata trovata.", "fr": "App ouverte. L’onglet exact est introuvable.", "de": "App geöffnet. Der genaue Tab wurde nicht gefunden.", "pt": "O app foi aberto. A aba exata não foi encontrada."],
        "Or write your own answer": ["es": "O escribe tu respuesta", "it": "Oppure scrivi la tua risposta", "fr": "Ou écrivez votre réponse", "de": "Oder schreib deine eigene Antwort", "pt": "Ou escreva sua resposta"],
        "Partly connected. Connect again to finish.": ["es": "Conectado en parte. Vuelve a conectar para terminar.", "it": "Collegato in parte. Collega di nuovo per completare.", "fr": "Partiellement connecté. Reconnectez pour terminer.", "de": "Teilweise verbunden. Verbinde erneut, um es abzuschließen.", "pt": "Conectado em parte. Conecte de novo para concluir."],
        "Pastes the path": ["es": "Pega la ruta", "it": "Incolla il percorso", "fr": "Colle le chemin", "de": "Fügt den Pfad ein", "pt": "Cola o caminho"],
        "Path copied. Paste it with Cmd+V.": ["es": "Ruta copiada. Pégala con Cmd+V.", "it": "Percorso copiato. Incollalo con Cmd+V.", "fr": "Chemin copié. Collez-le avec Cmd+V.", "de": "Pfad kopiert. Mit Cmd+V einfügen.", "pt": "Caminho copiado. Cole com Cmd+V."],
        "Path pasted where you were typing.": ["es": "Ruta pegada donde estabas escribiendo.", "it": "Percorso incollato dove stavi scrivendo.", "fr": "Chemin collé là où vous écriviez.", "de": "Pfad dort eingefügt, wo du geschrieben hast.", "pt": "Caminho colado onde você estava digitando."],
        "Play a sound": ["es": "Reproducir un sonido", "it": "Riproduci un suono", "fr": "Émettre un son", "de": "Ton abspielen", "pt": "Tocar um som"],
        "Preparing…": ["es": "Preparando…", "it": "Preparazione…", "fr": "Préparation…", "de": "Wird vorbereitet…", "pt": "Preparando…"],
        "Press Return after typing the text": ["es": "Pulsar Intro después de escribir el texto", "it": "Premi Invio dopo aver scritto il testo", "fr": "Appuyer sur Entrée après le texte", "de": "Nach dem Text Return drücken", "pt": "Pressionar Return depois do texto"],
        "Quit": ["es": "Salir", "it": "Esci", "fr": "Quitter", "de": "Beenden", "pt": "Sair"],
        "reading %@": ["es": "leyendo %@", "it": "legge %@", "fr": "lit %@", "de": "liest %@", "pt": "lendo %@"],
        "Ready": ["es": "Listo", "it": "Pronto", "fr": "Prêt", "de": "Bereit", "pt": "Pronto"],
        "Refresh": ["es": "Actualizar", "it": "Aggiorna", "fr": "Actualiser", "de": "Aktualisieren", "pt": "Atualizar"],
        "Remove hesitations such as “um”": ["es": "Quitar titubeos como «eh»", "it": "Rimuovi esitazioni come “ehm”", "fr": "Retirer les hésitations comme « euh »", "de": "Verzögerungslaute wie „äh“ entfernen", "pt": "Remover hesitações como “hã”"],
        "Rename": ["es": "Renombrar", "it": "Rinomina", "fr": "Renommer", "de": "Umbenennen", "pt": "Renomear"],
        "Rename chat": ["es": "Renombrar chat", "it": "Rinomina chat", "fr": "Renommer le chat", "de": "Chat umbenennen", "pt": "Renomear chat"],
        "Rename…": ["es": "Renombrar…", "it": "Rinomina…", "fr": "Renommer…", "de": "Umbenennen…", "pt": "Renomear…"],
        "Reset time unknown": ["es": "Renovación desconocida", "it": "Ripristino sconosciuto", "fr": "Réinitialisation inconnue", "de": "Zeitpunkt unbekannt", "pt": "Renovação desconhecida"],
        "Resets in %@": ["es": "Se renueva en %@", "it": "Si ripristina tra %@", "fr": "Réinitialisation dans %@", "de": "Neu in %@", "pt": "Renova em %@"],
        "Return sends, Shift + Return adds a line": ["es": "Intro envía, Mayús + Intro añade una línea", "it": "Invio spedisce, Maiusc + Invio va a capo", "fr": "Entrée envoie, Maj + Entrée ajoute une ligne", "de": "Return sendet, Umschalt + Return fügt eine Zeile ein", "pt": "Return envia, Shift + Return adiciona uma linha"],
        "running %@": ["es": "ejecutando %@", "it": "esegue %@", "fr": "exécute %@", "de": "führt %@ aus", "pt": "executando %@"],
        "Save image": ["es": "Guardar imagen", "it": "Salva immagine", "fr": "Enregistrer l’image", "de": "Bild speichern", "pt": "Salvar imagem"],
        "Saved to your Desktop.": ["es": "Guardada en tu Escritorio.", "it": "Salvata sulla Scrivania.", "fr": "Enregistrée sur votre bureau.", "de": "Auf deinem Schreibtisch gesichert.", "pt": "Salva na sua Mesa."],
        "searching %@": ["es": "buscando %@", "it": "cerca %@", "fr": "cherche %@", "de": "sucht %@", "pt": "buscando %@"],
        "Send": ["es": "Enviar", "it": "Invia", "fr": "Envoyer", "de": "Senden", "pt": "Enviar"],
        "Send Claude Code a message and its limits appear here.": ["es": "Envía un mensaje a Claude Code y sus límites aparecerán aquí.", "it": "Invia un messaggio a Claude Code e i suoi limiti appariranno qui.", "fr": "Envoyez un message à Claude Code et ses limites apparaîtront ici.", "de": "Schick Claude Code eine Nachricht, dann erscheinen seine Limits hier.", "pt": "Envie uma mensagem ao Claude Code e os limites dele aparecem aqui."],
        "Separated by commas": ["es": "Separados por comas", "it": "Separati da virgole", "fr": "Séparés par des virgules", "de": "Durch Kommas getrennt", "pt": "Separados por vírgulas"],
        "Settings": ["es": "Ajustes", "it": "Impostazioni", "fr": "Réglages", "de": "Einstellungen", "pt": "Ajustes"],
        "Show %d more": ["es": "Ver %d más", "it": "Mostra altri %d", "fr": "Afficher %d de plus", "de": "%d weitere anzeigen", "pt": "Mostrar mais %d"],
        "Show in Finder": ["es": "Mostrar en Finder", "it": "Mostra nel Finder", "fr": "Afficher dans le Finder", "de": "Im Finder zeigen", "pt": "Mostrar no Finder"],
        "Show less": ["es": "Ver menos", "it": "Mostra meno", "fr": "Voir moins", "de": "Weniger anzeigen", "pt": "Ver menos"],
        "Show or hide the notch": ["es": "Mostrar u ocultar el notch", "it": "Mostra o nascondi il notch", "fr": "Afficher ou masquer le notch", "de": "Notch ein- oder ausblenden", "pt": "Mostrar ou ocultar o notch"],
        "Shows live activity, approvals and limits": ["es": "Muestra actividad en vivo, aprobaciones y límites", "it": "Mostra attività in tempo reale, approvazioni e limiti", "fr": "Affiche l’activité en direct, les approbations et les limites", "de": "Zeigt Live-Aktivität, Freigaben und Limits", "pt": "Mostra atividade ao vivo, aprovações e limites"],
        "Shows the last reply": ["es": "Muestra la última respuesta", "it": "Mostra l'ultima risposta", "fr": "Affiche la dernière réponse", "de": "Zeigt die letzte Antwort", "pt": "Mostra a última resposta"],
        "Shows when a turn ends, approvals and limits": ["es": "Muestra cuándo termina un turno, aprobaciones y límites", "it": "Mostra quando finisce un turno, approvazioni e limiti", "fr": "Affiche la fin des tours, les approbations et les limites", "de": "Zeigt das Ende eines Durchgangs, Freigaben und Limits", "pt": "Mostra quando um turno termina, aprovações e limites"],
        "Space ready": ["es": "Space listo", "it": "Space pronto", "fr": "Space prêt", "de": "Space bereit", "pt": "Space pronto"],
        "SpeechAnalyzer doesn't support %@ yet.": ["es": "SpeechAnalyzer no soporta todavía %@.", "it": "SpeechAnalyzer non supporta ancora %@.", "fr": "SpeechAnalyzer ne prend pas encore en charge %@.", "de": "SpeechAnalyzer unterstützt %@ noch nicht.", "pt": "O SpeechAnalyzer ainda não suporta %@."],
        "SpeechAnalyzer isn't available on this Mac.": ["es": "SpeechAnalyzer no está disponible en este Mac.", "it": "SpeechAnalyzer non è disponibile su questo Mac.", "fr": "SpeechAnalyzer n’est pas disponible sur ce Mac.", "de": "SpeechAnalyzer ist auf diesem Mac nicht verfügbar.", "pt": "O SpeechAnalyzer não está disponível neste Mac."],
        "Spend": ["es": "Gasto", "it": "Spesa", "fr": "Dépenses", "de": "Ausgaben", "pt": "Gasto"],
        "Start Claude Code or Codex in a terminal and it shows up here.": ["es": "Inicia Claude Code o Codex en un terminal y aparecerá aquí.", "it": "Avvia Claude Code o Codex in un terminale e comparirà qui.", "fr": "Lancez Claude Code ou Codex dans un terminal et il apparaîtra ici.", "de": "Starte Claude Code oder Codex in einem Terminal, dann erscheint es hier.", "pt": "Inicie o Claude Code ou o Codex em um terminal e ele aparece aqui."],
        "Stop": ["es": "Detener", "it": "Ferma", "fr": "Arrêter", "de": "Stopp", "pt": "Parar"],
        "Stopped": ["es": "Detenido", "it": "Fermato", "fr": "Arrêté", "de": "Gestoppt", "pt": "Parado"],
        "stopped with an error": ["es": "detenido por un error", "it": "fermato da un errore", "fr": "arrêté sur une erreur", "de": "durch Fehler gestoppt", "pt": "parado com erro"],
        "Stopping…": ["es": "Deteniendo…", "it": "Arresto…", "fr": "Arrêt…", "de": "Wird gestoppt…", "pt": "Parando…"],
        "System default": ["es": "Idioma del sistema", "it": "Lingua di sistema", "fr": "Langue du système", "de": "Systemsprache", "pt": "Idioma do sistema"],
        "tasks finished": ["es": "tareas terminadas", "it": "attività completate", "fr": "tâches terminées", "de": "erledigte Aufgaben", "pt": "tarefas concluídas"],
        "That terminal isn't open any more.": ["es": "Ese terminal ya no está abierto.", "it": "Quel terminale non è più aperto.", "fr": "Ce terminal n’est plus ouvert.", "de": "Dieses Terminal ist nicht mehr geöffnet.", "pt": "Esse terminal não está mais aberto."],
        "That value isn't supported.": ["es": "Ese valor no es compatible.", "it": "Valore non supportato.", "fr": "Cette valeur n’est pas prise en charge.", "de": "Dieser Wert wird nicht unterstützt.", "pt": "Esse valor não é compatível."],
        "The agent didn't say what it wants to change. Decline, and ask it to show the changes first.": ["es": "El agente no ha dicho qué quiere cambiar. Deniega y pídele que muestre antes los cambios.", "it": "L'agente non ha detto cosa vuole modificare. Nega e chiedigli di mostrare prima le modifiche.", "fr": "L’agent n’a pas indiqué ce qu’il veut modifier. Refusez et demandez-lui de montrer d’abord les changements.", "de": "Der Agent hat nicht gesagt, was er ändern will. Lehne ab und bitte ihn, die Änderungen zuerst zu zeigen.", "pt": "O agente não disse o que quer alterar. Negue e peça que ele mostre as alterações antes."],
        "The agent didn't say which command it wants to run. Decline, and ask it to show the command first.": ["es": "El agente no ha dicho qué comando quiere ejecutar. Deniega y pídele que lo muestre antes.", "it": "L'agente non ha detto quale comando vuole eseguire. Nega e chiedigli di mostrarlo prima.", "fr": "L’agent n’a pas indiqué la commande à exécuter. Refusez et demandez-lui de la montrer d’abord.", "de": "Der Agent hat nicht gesagt, welchen Befehl er ausführen will. Lehne ab und bitte ihn, ihn zuerst zu zeigen.", "pt": "O agente não disse qual comando quer executar. Negue e peça que ele o mostre antes."],
        "The agent works in %@ and asks before changing anything.": ["es": "El agente trabaja en %@ y pregunta antes de cambiar nada.", "it": "L'agente lavora in %@ e chiede prima di modificare qualcosa.", "fr": "L’agent travaille dans %@ et demande avant toute modification.", "de": "Der Agent arbeitet in %@ und fragt vor jeder Änderung.", "pt": "O agente trabalha em %@ e pergunta antes de mudar qualquer coisa."],
        "The message didn't reach the agent. Try again.": ["es": "El mensaje no llegó al agente. Vuelve a intentarlo.", "it": "Il messaggio non è arrivato all'agente. Riprova.", "fr": "Le message n’est pas parvenu à l’agent. Réessayez.", "de": "Die Nachricht hat den Agenten nicht erreicht. Versuche es erneut.", "pt": "A mensagem não chegou ao agente. Tente de novo."],
        "The notch then shows what they are doing and lets you approve from here.": ["es": "Así el notch muestra qué están haciendo y te permite aprobar desde aquí.", "it": "Così il notch mostra cosa stanno facendo e ti permette di approvare da qui.", "fr": "Le notch montre alors ce qu’ils font et vous permet d’approuver d’ici.", "de": "Dann zeigt die Notch, was sie tun, und du kannst direkt hier freigeben.", "pt": "Assim o notch mostra o que eles estão fazendo e permite aprovar daqui."],
        "The project folder no longer exists.": ["es": "La carpeta del proyecto ya no existe.", "it": "La cartella del progetto non esiste più.", "fr": "Le dossier du projet n’existe plus.", "de": "Der Projektordner existiert nicht mehr.", "pt": "A pasta do projeto não existe mais."],
        "The response contains no valid JSON.": ["es": "La respuesta no contiene JSON válido.", "it": "La risposta non contiene JSON valido.", "fr": "La réponse ne contient pas de JSON valide.", "de": "Die Antwort enthält kein gültiges JSON.", "pt": "A resposta não contém JSON válido."],
        "The response includes no usage limits.": ["es": "La respuesta no incluye límites de uso.", "it": "La risposta non include limiti di utilizzo.", "fr": "La réponse n’inclut aucune limite d’utilisation.", "de": "Die Antwort enthält keine Nutzungslimits.", "pt": "A resposta não inclui limites de uso."],
        "The settings file changed while saving. Nothing was overwritten; try again.": ["es": "El archivo de ajustes cambió mientras se guardaba. No se ha sobrescrito nada; vuelve a intentarlo.", "it": "Il file delle impostazioni è cambiato durante il salvataggio. Nulla è stato sovrascritto; riprova.", "fr": "Le fichier de réglages a changé pendant l’enregistrement. Rien n’a été écrasé ; réessayez.", "de": "Die Einstellungsdatei hat sich beim Sichern geändert. Nichts wurde überschrieben; versuche es erneut.", "pt": "O arquivo de ajustes mudou durante o salvamento. Nada foi sobrescrito; tente de novo."],
        "thinking…": ["es": "pensando…", "it": "sta pensando…", "fr": "réfléchit…", "de": "denkt nach…", "pt": "pensando…"],
        "This chat isn't tied to a project": ["es": "Este chat no está ligado a un proyecto", "it": "Questa chat non è legata a un progetto", "fr": "Ce chat n’est lié à aucun projet", "de": "Dieser Chat gehört zu keinem Projekt", "pt": "Este chat não está ligado a um projeto"],
        "This is only the beginning. Open the full request to see everything.": ["es": "Esto es solo el principio. Abre la solicitud completa para verlo todo.", "it": "Questo è solo l'inizio. Apri la richiesta completa per vedere tutto.", "fr": "Ce n’est que le début. Ouvrez la demande complète pour tout voir.", "de": "Das ist nur der Anfang. Öffne die vollständige Anfrage, um alles zu sehen.", "pt": "Isto é só o começo. Abra o pedido completo para ver tudo."],
        "This message is too long. Keep it under 64 KB, or put the text in a file.": ["es": "El mensaje es demasiado largo. No pases de 64 KB o pon el texto en un archivo.", "it": "Il messaggio è troppo lungo. Resta sotto i 64 KB o metti il testo in un file.", "fr": "Ce message est trop long. Restez sous 64 Ko ou placez le texte dans un fichier.", "de": "Die Nachricht ist zu lang. Bleib unter 64 KB oder lege den Text in eine Datei.", "pt": "A mensagem é longa demais. Fique abaixo de 64 KB ou coloque o texto em um arquivo."],
        "This request is too long to review here. Answer it in the terminal.": ["es": "La solicitud es demasiado larga para revisarla aquí. Respóndela en el terminal.", "it": "La richiesta è troppo lunga per essere controllata qui. Rispondi nel terminale.", "fr": "Cette demande est trop longue pour être vérifiée ici. Répondez-y dans le terminal.", "de": "Diese Anfrage ist zu lang, um sie hier zu prüfen. Beantworte sie im Terminal.", "pt": "O pedido é longo demais para revisar aqui. Responda no terminal."],
        "This request is too long to review here. Decline, and ask for a smaller step.": ["es": "La solicitud es demasiado larga para revisarla aquí. Deniega y pide un paso más pequeño.", "it": "La richiesta è troppo lunga per essere controllata qui. Nega e chiedi un passo più piccolo.", "fr": "Cette demande est trop longue pour être vérifiée ici. Refusez et demandez une étape plus petite.", "de": "Diese Anfrage ist zu lang, um sie hier zu prüfen. Lehne ab und bitte um einen kleineren Schritt.", "pt": "O pedido é longo demais para revisar aqui. Negue e peça um passo menor."],
        "Tool": ["es": "Herramienta", "it": "Strumento", "fr": "Outil", "de": "Werkzeug", "pt": "Ferramenta"],
        "top project": ["es": "proyecto principal", "it": "progetto principale", "fr": "projet principal", "de": "Top-Projekt", "pt": "projeto principal"],
        "Transcribing…": ["es": "Transcribiendo…", "it": "Trascrizione…", "fr": "Transcription…", "de": "Wird transkribiert…", "pt": "Transcrevendo…"],
        "Try again": ["es": "Reintentar", "it": "Riprova", "fr": "Réessayer", "de": "Erneut versuchen", "pt": "Tentar de novo"],
        "Turn on AgentNotch in System Settings → Privacy & Security → Accessibility.": ["es": "Activa AgentNotch en Ajustes del Sistema → Privacidad y seguridad → Accesibilidad.", "it": "Attiva AgentNotch in Impostazioni di Sistema → Privacy e sicurezza → Accessibilità.", "fr": "Activez AgentNotch dans Réglages Système → Confidentialité et sécurité → Accessibilité.", "de": "Aktiviere AgentNotch in Systemeinstellungen → Datenschutz & Sicherheit → Bedienungshilfen.", "pt": "Ative o AgentNotch em Ajustes do Sistema → Privacidade e Segurança → Acessibilidade."],
        "Update": ["es": "Actualizar", "it": "Aggiorna", "fr": "Mettre à jour", "de": "Aktualisieren", "pt": "Atualizar"],
        "Update %@": ["es": "Actualizar %@", "it": "Aggiorna %@", "fr": "Mettre à jour %@", "de": "%@ aktualisieren", "pt": "Atualizar %@"],
        "Update the connection so the notch also notices when a turn is stopped or fails.": ["es": "Actualiza la conexión para que el notch detecte también cuándo un turno se detiene o falla.", "it": "Aggiorna il collegamento così il notch si accorge anche dei turni interrotti o falliti.", "fr": "Mettez à jour la connexion pour que le notch détecte aussi les tours arrêtés ou en échec.", "de": "Aktualisiere die Verbindung, damit die Notch auch gestoppte oder fehlgeschlagene Durchgänge bemerkt.", "pt": "Atualize a conexão para o notch perceber também quando um turno é interrompido ou falha."],
        "Update to also notice turns that are stopped or fail": ["es": "Actualiza para detectar también los turnos que se detienen o fallan", "it": "Aggiorna per rilevare anche i turni interrotti o falliti", "fr": "Mettez à jour pour détecter aussi les tours arrêtés ou en échec", "de": "Aktualisieren, um auch gestoppte oder fehlgeschlagene Durchgänge zu bemerken", "pt": "Atualize para perceber também turnos interrompidos ou com falha"],
        "Updated %@ ago": ["es": "Actualizado hace %@", "it": "Aggiornato %@ fa", "fr": "Mis à jour il y a %@", "de": "Vor %@ aktualisiert", "pt": "Atualizado há %@"],
        "Updated just now": ["es": "Actualizado ahora mismo", "it": "Aggiornato adesso", "fr": "Mis à jour à l’instant", "de": "Gerade aktualisiert", "pt": "Atualizado agora"],
        "Use the microphone": ["es": "Usar el micrófono", "it": "Usare il microfono", "fr": "Utiliser le micro", "de": "Mikrofon verwenden", "pt": "Usar o microfone"],
        "using %@": ["es": "usando %@", "it": "usa %@", "fr": "utilise %@", "de": "nutzt %@", "pt": "usando %@"],
        "Version": ["es": "Versión", "it": "Versione", "fr": "Version", "de": "Version", "pt": "Versão"],
        "Voice": ["es": "Voz", "it": "Voce", "fr": "Voix", "de": "Sprache", "pt": "Voz"],
        "Voice error": ["es": "Error de voz", "it": "Errore vocale", "fr": "Erreur vocale", "de": "Sprachfehler", "pt": "Erro de voz"],
        "waiting for you": ["es": "te espera", "it": "ti aspetta", "fr": "vous attend", "de": "wartet auf dich", "pt": "esperando você"],
        "Waiting for you in the terminal": ["es": "Te esperan en el terminal", "it": "In attesa di te nel terminale", "fr": "En attente de vous dans le terminal", "de": "Wartet im Terminal auf dich", "pt": "Esperando por você no terminal"],
        "Waiting for your decision": ["es": "Espera tu decisión", "it": "In attesa della tua decisione", "fr": "Attend votre décision", "de": "Wartet auf deine Entscheidung", "pt": "Aguarda sua decisão"],
        "What should we work on?": ["es": "¿En qué trabajamos?", "it": "Su cosa lavoriamo?", "fr": "Sur quoi travaillons-nous ?", "de": "Woran arbeiten wir?", "pt": "No que vamos trabalhar?"],
        "When a limit reaches 80% or 95%, or resets": ["es": "Cuando un límite llega al 80% o al 95%, o se renueva", "it": "Quando un limite arriva all'80% o al 95%, o si ripristina", "fr": "Quand une limite atteint 80% ou 95%, ou se réinitialise", "de": "Wenn ein Limit 80% oder 95% erreicht oder zurückgesetzt wird", "pt": "Quando um limite chega a 80% ou 95%, ou é renovado"],
        "When an agent finishes or asks something": ["es": "Cuando un agente termina o pregunta algo", "it": "Quando un agente finisce o chiede qualcosa", "fr": "Quand un agent termine ou pose une question", "de": "Wenn ein Agent fertig ist oder etwas fragt", "pt": "Quando um agente termina ou pergunta algo"],
        "working": ["es": "trabajando", "it": "al lavoro", "fr": "en cours", "de": "arbeitet", "pt": "trabalhando"],
        "Working…": ["es": "Trabajando…", "it": "Al lavoro…", "fr": "En cours…", "de": "Arbeitet…", "pt": "Trabalhando…"],
        "Works in your terminal and code editor. Release it and the text is typed for you.": ["es": "Funciona en tu terminal y tu editor de código. Suéltalo y el texto se escribe solo.", "it": "Funziona nel terminale e nell'editor di codice. Rilascialo e il testo viene scritto per te.", "fr": "Fonctionne dans votre terminal et votre éditeur de code. Relâchez et le texte s’écrit tout seul.", "de": "Funktioniert im Terminal und im Code-Editor. Lass los, und der Text wird für dich getippt.", "pt": "Funciona no terminal e no editor de código. Solte e o texto é digitado para você."],
        "You": ["es": "Tú", "it": "Tu", "fr": "Vous", "de": "Du", "pt": "Você"],
        "You switched apps, so nothing was pasted. The text is in the Voice tab.": ["es": "Cambiaste de app, así que no se ha pegado nada. El texto está en la pestaña Voz.", "it": "Hai cambiato app, quindi non è stato incollato nulla. Il testo è nella scheda Voce.", "fr": "Vous avez changé d’app, rien n’a donc été collé. Le texte est dans l’onglet Voix.", "de": "Du hast die App gewechselt, daher wurde nichts eingefügt. Der Text steht im Tab „Sprache“.", "pt": "Você trocou de app, então nada foi colado. O texto está na aba Voz."],
        "Your agents can tell AgentNotch more": ["es": "Tus agentes pueden contarle más a AgentNotch", "it": "I tuoi agenti possono dire di più ad AgentNotch", "fr": "Vos agents peuvent en dire plus à AgentNotch", "de": "Deine Agenten können AgentNotch mehr mitteilen", "pt": "Seus agentes podem contar mais ao AgentNotch"],
        "Your project files are not touched.": ["es": "Los archivos de tu proyecto no se tocan.", "it": "I file del tuo progetto non vengono toccati.", "fr": "Les fichiers de votre projet ne sont pas touchés.", "de": "Deine Projektdateien bleiben unberührt.", "pt": "Os arquivos do seu projeto não são alterados."],
        "Your voice is turned into text on this Mac.": ["es": "Tu voz se convierte en texto en este Mac.", "it": "La tua voce viene trasformata in testo su questo Mac.", "fr": "Votre voix est convertie en texte sur ce Mac.", "de": "Deine Stimme wird auf diesem Mac in Text umgewandelt.", "pt": "Sua voz é transformada em texto neste Mac."],
        "Your week": ["es": "Tu semana", "it": "La tua settimana", "fr": "Votre semaine", "de": "Deine Woche", "pt": "Sua semana"],
    ]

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
