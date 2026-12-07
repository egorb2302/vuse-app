import '../topics.dart';

const topicsPt = [
  PreparedTopic(
    id: 'go-nil',
    title: 'Nil em Go',
    category: 'Programação',
    question: 'Neste exemplo, o que acontece antes da verificação do erro e o que um erro nil diz a você?',
    source: 'No exemplo if err := app.Run(); err != nil { log.Fatal(err) }, app.Run() é executado primeiro e retorna um valor de erro. Se err é nil, nenhum erro foi retornado. Se err não é nil, log.Fatal(err) imprime o erro e encerra o programa. A condição verifica um resultado; ela não autoriza a função a ser executada. Esta explicação trata de um valor de erro neste exemplo, não de todos os usos possíveis de nil em Go.',
    sourceLabel: 'trecho de aprendizado do vuse, baseado na especificação de Go e no pacote log',
    sourceUrl: 'https://go.dev/ref/spec#If_statements',
    transferQuestion: 'Suponha que a condição seja alterada para err == nil e seu corpo imprima "success". Quando esse corpo seria executado e app.Run() já teria sido executado?',
  ),
  PreparedTopic(
    id: 'orbit',
    title: 'Por que os satélites permanecem em órbita',
    category: 'Espaço',
    question: 'Por que um satélite consegue continuar se movendo ao redor da Terra enquanto a gravidade ainda o puxa?',
    source: 'Em um modelo simplificado Terra-satélite, a gravidade puxa o satélite em direção à Terra. O satélite também tem velocidade lateral. A gravidade muda continuamente a direção do seu movimento, e por isso ele segue uma trajetória curva ao redor da Terra. Um satélite em órbita está em queda livre contínua; ele não escapou da gravidade. Neste modelo, um satélite sem velocidade lateral cairia em direção à Terra. Este trecho ignora a resistência do ar e outros corpos.',
    sourceLabel: 'trecho de aprendizado do vuse, baseado no NASA Space Place',
    sourceUrl: 'https://spaceplace.nasa.gov/orbits/en/',
    transferQuestion: 'Neste modelo simplificado, imagine que um satélite perde de repente toda a sua velocidade lateral. O que acontece em seguida e por quê?',
  ),
  PreparedTopic(
    id: 'recall',
    title: 'Lembrar antes de reler',
    category: 'Aprendizado',
    question: 'Em que tentar lembrar um trecho difere de relê-lo e para que serve o feedback?',
    source: 'Reler torna o material novamente disponível para ser visto. A prática de recuperação pede que o aprendiz reconstrua a informação de memória antes de olhar para o material. Uma tentativa imediata bem-sucedida não garante retenção a longo prazo. Uma tentativa posterior pode mostrar o que o aprendiz ainda consegue recuperar. O feedback pode ajudar a corrigir erros depois de uma tentativa. Nenhum resultado isolado de prática prova o domínio de um tópico inteiro.',
    sourceLabel: 'trecho de aprendizado do vuse, baseado em pesquisas sobre prática de recuperação',
    sourceUrl: 'https://pubmed.ncbi.nlm.nih.gov/21252317/',
    transferQuestion: 'Um aprendiz repete uma explicação perfeitamente logo depois de lê-la. O que você pediria a ele para fazer alguns dias depois, e o que isso verificaria?',
  ),
];
