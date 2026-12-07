import 'topics/ar.dart';
import 'topics/de.dart';
import 'topics/en.dart';
import 'topics/es.dart';
import 'topics/fr.dart';
import 'topics/hi.dart';
import 'topics/ja.dart';
import 'topics/pt.dart';
import 'topics/ru.dart';
import 'topics/zh.dart';

class PreparedTopic {
  const PreparedTopic({
    required this.id,
    required this.title,
    required this.category,
    required this.question,
    required this.source,
    required this.sourceLabel,
    required this.sourceUrl,
    required this.transferQuestion,
  });
  final String id;
  final String title;
  final String category;
  final String question;
  final String source;
  final String sourceLabel;
  final String sourceUrl;
  final String transferQuestion;
}

const preparedTopics = topicsEn;

const topicsByLanguage = <String, List<PreparedTopic>>{
  'en': topicsEn,
  'ru': topicsRu,
  'es': topicsEs,
  'pt': topicsPt,
  'fr': topicsFr,
  'de': topicsDe,
  'zh': topicsZh,
  'ja': topicsJa,
  'hi': topicsHi,
  'ar': topicsAr,
};

List<PreparedTopic> preparedTopicsFor(String language) =>
    topicsByLanguage[language] ?? topicsEn;
