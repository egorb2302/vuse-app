import '../topics.dart';

const topicsDe = [
  PreparedTopic(
    id: 'go-nil',
    title: 'Nil in Go',
    category: 'Programmieren',
    question: 'Was passiert in diesem Beispiel vor der Fehlerprüfung, und was sagt ein nil-Fehler aus?',
    source: 'Im Beispiel if err := app.Run(); err != nil { log.Fatal(err) } wird zuerst app.Run() ausgeführt und gibt einen Fehlerwert zurück. Ist err gleich nil, wurde kein Fehler zurückgegeben. Ist err nicht nil, gibt log.Fatal(err) den Fehler aus und beendet das Programm. Die Bedingung prüft ein Ergebnis; sie gibt die Ausführung der Funktion nicht erst frei. Diese Erklärung betrifft einen Fehlerwert in diesem Beispiel, nicht jede mögliche Verwendung von nil in Go.',
    sourceLabel:
        'vuse-Lerntext, basierend auf der Go-Spezifikation und dem Paket log',
    sourceUrl: 'https://go.dev/ref/spec#If_statements',
    transferQuestion: 'Angenommen, die Bedingung wird zu err == nil geändert und ihr Rumpf gibt „success“ aus. Wann würde dieser Rumpf ausgeführt, und wurde app.Run() schon ausgeführt?',
  ),
  PreparedTopic(
    id: 'orbit',
    title: 'Warum Satelliten in der Umlaufbahn bleiben',
    category: 'Weltraum',
    question: 'Warum kann ein Satellit sich weiter um die Erde bewegen, obwohl die Schwerkraft noch an ihm zieht?',
    source: 'In einem vereinfachten Modell von Erde und Satellit zieht die Schwerkraft den Satelliten zur Erde. Der Satellit hat außerdem eine seitliche Geschwindigkeit. Die Schwerkraft ändert fortlaufend die Richtung seiner Bewegung, sodass er einer gekrümmten Bahn um die Erde folgt. Ein umlaufender Satellit befindet sich im ständigen freien Fall; er ist der Schwerkraft nicht entkommen. In diesem Modell würde ein Satellit ohne seitliche Geschwindigkeit zur Erde fallen. Dieser Text ignoriert Luftwiderstand und andere Körper.',
    sourceLabel: 'vuse-Lerntext, basierend auf NASA Space Place',
    sourceUrl: 'https://spaceplace.nasa.gov/orbits/en/',
    transferQuestion: 'Stell dir in diesem vereinfachten Modell vor, ein Satellit verliert plötzlich seine gesamte seitliche Geschwindigkeit. Was passiert dann, und warum?',
  ),
  PreparedTopic(
    id: 'recall',
    title: 'Erinnern vor dem erneuten Lesen',
    category: 'Lernen',
    question: 'Wie unterscheidet sich der Versuch, sich an einen Text zu erinnern, vom erneuten Lesen, und wozu dient Feedback?',
    source: 'Erneutes Lesen macht den Stoff wieder zum Anschauen verfügbar. Abrufübung verlangt von einer lernenden Person, Informationen aus dem Gedächtnis zu rekonstruieren, bevor sie den Stoff ansieht. Ein erfolgreicher sofortiger Versuch garantiert keine langfristige Behaltensleistung. Ein späterer Versuch kann zeigen, was die lernende Person noch abrufen kann. Feedback kann helfen, Fehler nach einem Versuch zu korrigieren. Kein einzelnes Übungsergebnis beweist die Beherrschung eines ganzen Themas.',
    sourceLabel: 'vuse-Lerntext, basierend auf Forschung zur Abrufübung',
    sourceUrl: 'https://pubmed.ncbi.nlm.nih.gov/21252317/',
    transferQuestion: 'Eine lernende Person wiederholt direkt nach dem Lesen eine Erklärung perfekt. Was würdest du sie einige Tage später tun lassen, und was würde das prüfen?',
  ),
];
