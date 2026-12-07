import '../topics.dart';

const topicsEs = [
  PreparedTopic(
    id: 'go-nil',
    title: 'Nil en Go',
    category: 'Programación',
    question: 'En este ejemplo, ¿qué ocurre antes de la comprobación del error y qué te indica un error nil?',
    source: 'En el ejemplo if err := app.Run(); err != nil { log.Fatal(err) }, app.Run() se ejecuta primero y devuelve un valor de error. Si err es nil, no se devolvió ningún error. Si err no es nil, log.Fatal(err) imprime el error y termina el programa. La condición comprueba un resultado; no autoriza a la función a ejecutarse. Esta explicación se refiere a un valor de error en este ejemplo, no a todos los usos posibles de nil en Go.',
    sourceLabel: 'pasaje de aprendizaje de vuse, basado en la especificación de Go y el paquete log',
    sourceUrl: 'https://go.dev/ref/spec#If_statements',
    transferQuestion: 'Supón que la condición se cambia a err == nil y su cuerpo imprime "success". ¿Cuándo se ejecutaría ese cuerpo y app.Run() ya se habría ejecutado?',
  ),
  PreparedTopic(
    id: 'orbit',
    title: 'Por qué los satélites se mantienen en órbita',
    category: 'Espacio',
    question: '¿Por qué un satélite puede seguir moviéndose alrededor de la Tierra mientras la gravedad sigue tirando de él?',
    source: 'En un modelo simplificado Tierra-satélite, la gravedad atrae al satélite hacia la Tierra. El satélite también tiene velocidad lateral. La gravedad cambia continuamente la dirección de su movimiento, por lo que sigue una trayectoria curva alrededor de la Tierra. Un satélite en órbita está en caída libre continua; no ha escapado de la gravedad. En este modelo, un satélite sin velocidad lateral caería hacia la Tierra. Este pasaje ignora la resistencia del aire y otros cuerpos.',
    sourceLabel: 'pasaje de aprendizaje de vuse, basado en NASA Space Place',
    sourceUrl: 'https://spaceplace.nasa.gov/orbits/en/',
    transferQuestion: 'En este modelo simplificado, imagina que un satélite pierde de repente toda su velocidad lateral. ¿Qué ocurre después y por qué?',
  ),
  PreparedTopic(
    id: 'recall',
    title: 'Recordar antes de releer',
    category: 'Aprendizaje',
    question: '¿En qué se diferencia intentar recordar un pasaje de releerlo y para qué sirve la retroalimentación?',
    source: 'Releer hace que el material vuelva a estar disponible para mirarlo. La práctica de recuperación pide al aprendiz que reconstruya la información de memoria antes de mirar el material. Un intento inmediato exitoso no garantiza la retención a largo plazo. Un intento posterior puede mostrar qué es capaz de recuperar todavía el aprendiz. La retroalimentación puede ayudar a corregir errores después de un intento. Ningún resultado de práctica por sí solo demuestra el dominio de un tema completo.',
    sourceLabel: 'pasaje de aprendizaje de vuse, basado en la investigación sobre la práctica de recuperación',
    sourceUrl: 'https://pubmed.ncbi.nlm.nih.gov/21252317/',
    transferQuestion: 'Un aprendiz repite una explicación a la perfección justo después de leerla. ¿Qué le pedirías que hiciera unos días después y qué comprobaría eso?',
  ),
];
