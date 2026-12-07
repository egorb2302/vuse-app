import '../topics.dart';

const topicsZh = [
  PreparedTopic(
    id: 'go-nil',
    title: 'Go 中的 nil',
    category: '编程',
    question: '在这个示例中，错误检查之前发生了什么？nil 错误告诉了你什么？',
    source: '在示例 if err := app.Run(); err != nil { log.Fatal(err) } 中，app.Run() 先执行，并返回一个错误值。如果 err 为 nil，就表示没有返回错误。如果 err 不为 nil，log.Fatal(err) 会打印该错误并终止程序。这个条件检查的是一个结果；它并不决定函数是否被允许运行。这段说明讲的是本示例中的错误值，而不是 Go 中 nil 的所有可能用法。',
    sourceLabel: 'vuse 学习段落，依据 Go 语言规范和 log 包编写',
    sourceUrl: 'https://go.dev/ref/spec#If_statements',
    transferQuestion:
        '假设把条件改成 err == nil，并让其代码块打印“success”。这个代码块什么时候会运行？app.Run() 是否已经执行过了？',
  ),
  PreparedTopic(
    id: 'orbit',
    title: '卫星为什么能留在轨道上',
    category: '太空',
    question: '重力仍在拉着卫星，它为什么还能绕着地球不停运动？',
    source: '在简化的地球—卫星模型中，重力把卫星拉向地球。卫星同时还有横向速度。重力不断改变它的运动方向，所以它沿着一条弯曲的路径绕地球运行。在轨道上运行的卫星处于持续的自由落体状态；它并没有摆脱重力。在这个模型中，没有横向速度的卫星会朝地球落下。这段文字忽略了空气阻力和其他天体。',
    sourceLabel: 'vuse 学习段落，依据 NASA Space Place 编写',
    sourceUrl: 'https://spaceplace.nasa.gov/orbits/en/',
    transferQuestion: '在这个简化模型中，想象一颗卫星突然失去了全部横向速度。接下来会发生什么？为什么？',
  ),
  PreparedTopic(
    id: 'recall',
    title: '先回忆，再重读',
    category: '学习',
    question: '尝试回忆一段文字与重读它有什么不同？反馈的作用是什么？',
    source: '重读让材料可以再次被查看。提取练习则要求学习者在查看材料之前，先凭记忆重建信息。一次成功的即时尝试并不能保证长期记住。之后再做一次尝试，可以显示学习者还能提取出什么。反馈可以帮助在尝试之后纠正错误。没有哪一次练习的结果能证明一个人掌握了整个主题。',
    sourceLabel: 'vuse 学习段落，依据提取练习的研究编写',
    sourceUrl: 'https://pubmed.ncbi.nlm.nih.gov/21252317/',
    transferQuestion: '一位学习者在读完之后立刻把讲解完美地复述了一遍。几天后你会让他做什么？这样做检查的是什么？',
  ),
];
