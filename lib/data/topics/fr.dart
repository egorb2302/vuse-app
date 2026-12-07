import '../topics.dart';

const topicsFr = [
  PreparedTopic(
    id: 'go-nil',
    title: 'Nil en Go',
    category: 'Programmation',
    question: 'Dans cet exemple, que se passe-t-il avant la vérification de l’erreur, et qu’indique une erreur nil ?',
    source: 'Dans l’exemple if err := app.Run(); err != nil { log.Fatal(err) }, app.Run() s’exécute en premier et renvoie une valeur d’erreur. Si err vaut nil, aucune erreur n’a été renvoyée. Si err n’est pas nil, log.Fatal(err) affiche l’erreur et arrête le programme. La condition vérifie un résultat ; elle n’autorise pas l’exécution de la fonction. Cette explication concerne une valeur d’erreur dans cet exemple, pas tous les usages possibles de nil en Go.',
    sourceLabel: 'Passage d’apprentissage vuse, d’après la spécification Go et le paquet log',
    sourceUrl: 'https://go.dev/ref/spec#If_statements',
    transferQuestion: 'Suppose que la condition devienne err == nil et que son corps affiche « success ». Quand ce corps s’exécuterait-il, et app.Run() a-t-il déjà été exécuté ?',
  ),
  PreparedTopic(
    id: 'orbit',
    title: 'Pourquoi les satellites restent en orbite',
    category: 'Espace',
    question: 'Pourquoi un satellite peut-il continuer à se déplacer autour de la Terre alors que la gravité l’attire toujours ?',
    source: 'Dans un modèle simplifié Terre-satellite, la gravité attire le satellite vers la Terre. Le satellite a aussi une vitesse latérale. La gravité change continuellement la direction de son mouvement, il suit donc une trajectoire courbe autour de la Terre. Un satellite en orbite est en chute libre continue ; il n’a pas échappé à la gravité. Dans ce modèle, un satellite sans vitesse latérale tomberait vers la Terre. Ce passage ignore la résistance de l’air et les autres corps.',
    sourceLabel: 'Passage d’apprentissage vuse, d’après NASA Space Place',
    sourceUrl: 'https://spaceplace.nasa.gov/orbits/en/',
    transferQuestion: 'Dans ce modèle simplifié, imagine qu’un satellite perde soudain toute sa vitesse latérale. Que se passe-t-il ensuite, et pourquoi ?',
  ),
  PreparedTopic(
    id: 'recall',
    title: 'Se rappeler avant de relire',
    category: 'Apprentissage',
    question: 'En quoi essayer de se rappeler un passage diffère-t-il de le relire, et à quoi sert le retour ?',
    source: 'La relecture rend le contenu disponible pour le regarder à nouveau. La pratique de récupération demande à l’apprenant de reconstruire l’information de mémoire avant de regarder le contenu. Une tentative immédiate réussie ne garantit pas la rétention à long terme. Une tentative ultérieure peut montrer ce que l’apprenant peut encore retrouver. Le retour peut aider à corriger les erreurs après une tentative. Aucun résultat isolé ne prouve la maîtrise d’un sujet entier.',
    sourceLabel: 'Passage d’apprentissage vuse, d’après la recherche sur la pratique de récupération',
    sourceUrl: 'https://pubmed.ncbi.nlm.nih.gov/21252317/',
    transferQuestion: 'Un apprenant répète parfaitement une explication juste après l’avoir lue. Que lui demanderais-tu de faire quelques jours plus tard, et qu’est-ce que cela vérifierait ?',
  ),
];
