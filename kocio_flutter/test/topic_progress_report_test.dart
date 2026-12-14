import 'package:flutter_test/flutter_test.dart';
import 'package:kocio/main.dart';

void main() {
  test('catalog progress replaces duplicate legacy topic rows', () {
    final rows = _mergeTopicProgressRows(
      [
        {
          'progress_percent': 72,
          'exam_topics': {
            'name': 'Problemler',
            'exam_subjects': {'name': 'Matematik'},
          },
        },
      ],
      [
        {
          'subject': 'Matematik',
          'topic': 'Problemler',
          'percent': 10,
          'completed': false,
        },
        {
          'subject': 'Tarih',
          'topic': 'İlk Türk Devletleri',
          'percent': 25,
          'completed': false,
        },
      ],
    );

    expect(rows, hasLength(2));
    final math = rows.singleWhere((row) => row['subject'] == 'Matematik');
    expect(math['percent'], 72);
    expect(math['completed'], false);
    expect(
      rows.any((row) =>
          row['subject'] == 'Tarih' &&
          row['topic'] == 'İlk Türk Devletleri'),
      isTrue,
    );
  });

  test('100 percent catalog progress is marked completed', () {
    final rows = _mergeTopicProgressRows(
      [
        {
          'progress_percent': 100,
          'exam_topics': {
            'name': 'Sözcükte Anlam',
            'exam_subjects': {'name': 'Türkçe'},
          },
        },
      ],
      const [],
    );

    expect(rows, hasLength(1));
    expect(rows.single['completed'], isTrue);
  });
}
