import '../topics.dart';

const topicsEn = [
  PreparedTopic(
    id: 'go-nil',
    title: 'Nil in Go',
    category: 'Programming',
    question: 'In this example, what happens before the error check, and what does a nil error tell you?',
    source: 'In the example if err := app.Run(); err != nil { log.Fatal(err) }, app.Run() executes first and returns an error value. If err is nil, no error was returned. If err is not nil, log.Fatal(err) prints the error and terminates the program. The condition checks a result; it does not authorize the function to run. This explanation concerns an error value in this example, not every possible use of nil in Go.',
    sourceLabel:
        'vuse learning passage, based on the Go specification and log package',
    sourceUrl: 'https://go.dev/ref/spec#If_statements',
    transferQuestion: 'Suppose the condition is changed to err == nil and its body prints "success". When would that body run, and has app.Run() already executed?',
  ),
  PreparedTopic(
    id: 'orbit',
    title: 'Why satellites stay in orbit',
    category: 'Space',
    question: 'Why can a satellite keep moving around Earth while gravity is still pulling on it?',
    source: 'In a simplified Earth-satellite model, gravity pulls the satellite toward Earth. The satellite also has sideways velocity. Gravity continually changes the direction of its motion, so it follows a curved path around Earth. An orbiting satellite is in continuous free fall; it has not escaped gravity. In this model, a satellite with no sideways velocity would fall toward Earth. This passage ignores air resistance and other bodies.',
    sourceLabel: 'vuse learning passage, based on NASA Space Place',
    sourceUrl: 'https://spaceplace.nasa.gov/orbits/en/',
    transferQuestion: 'In this simplified model, imagine a satellite suddenly loses all its sideways velocity. What happens next, and why?',
  ),
  PreparedTopic(
    id: 'recall',
    title: 'Recall before rereading',
    category: 'Learning',
    question: 'How does trying to recall a passage differ from rereading it, and what is feedback for?',
    source: 'Rereading makes the material available to look at again. Retrieval practice asks a learner to reconstruct information from memory before looking at the material. A successful immediate attempt does not guarantee long-term retention. A later attempt can show what the learner can still retrieve. Feedback can help correct mistakes after an attempt. No single practice result proves mastery of an entire topic.',
    sourceLabel: 'vuse learning passage, based on retrieval-practice research',
    sourceUrl: 'https://pubmed.ncbi.nlm.nih.gov/21252317/',
    transferQuestion: 'A learner repeats an explanation perfectly immediately after reading it. What would you ask them to do a few days later, and what would that check?',
  ),
];
