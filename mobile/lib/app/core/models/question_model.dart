String questionHtmlToPlainText(Object? value) {
  var text = value?.toString() ?? '';
  if (!text.contains('<') && !text.contains('&')) return text.trim();

  text = text
      .replaceAll(RegExp(r'<\s*br\s*/?\s*>', caseSensitive: false), '\n')
      .replaceAll(
          RegExp(r'</\s*(p|div|li|h[1-6]|tr)\s*>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<\s*li(?:\s[^>]*)?>', caseSensitive: false), '• ')
      .replaceAll(RegExp(r'<[^>]+>', multiLine: true), '')
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');

  const namedEntities = {
    '&nbsp;': ' ',
    '&amp;': '&',
    '&lt;': '<',
    '&gt;': '>',
    '&quot;': '"',
    '&#39;': "'",
    '&apos;': "'",
  };
  namedEntities.forEach((entity, replacement) {
    text = text.replaceAll(entity, replacement);
  });
  text = text.replaceAllMapped(RegExp(r'&#(x[0-9a-fA-F]+|\d+);'), (match) {
    final raw = match.group(1)!;
    final code = raw.toLowerCase().startsWith('x')
        ? int.tryParse(raw.substring(1), radix: 16)
        : int.tryParse(raw);
    return code == null ? match.group(0)! : String.fromCharCode(code);
  });

  return text
      .split('\n')
      .map((line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
      .where((line) => line.isNotEmpty)
      .join('\n')
      .trim();
}

class QuestionOption {
  final String label;
  final String text;

  QuestionOption({required this.label, required this.text});

  factory QuestionOption.fromJson(Map<String, dynamic> json) {
    return QuestionOption(
      label: json['label']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {'label': label, 'text': text};

  String get displayText => questionHtmlToPlainText(text);
}

class QuestionModel {
  final String id;
  final String subject;
  final String classLevel;
  final String topic;
  final String questionText;
  final String qType; // "mcq" or "typed"
  final List<QuestionOption>? options;
  final int? correctIndex;
  final String? correctAnswerText;
  final String? explanation;
  final double positiveMarks;
  final double negativeMarks;
  final String difficulty;
  final String? imageUrl;
  final String? createdBy;
  final String? createdAt;
  final Map<String, dynamic>? attempt;

  QuestionModel({
    required this.id,
    this.subject = 'maths',
    required this.classLevel,
    required this.topic,
    required this.questionText,
    this.qType = 'mcq',
    this.options,
    this.correctIndex,
    this.correctAnswerText,
    this.explanation,
    this.positiveMarks = 1.0,
    this.negativeMarks = 0.25,
    this.difficulty = 'medium',
    this.imageUrl,
    this.createdBy,
    this.createdAt,
    this.attempt,
  });

  /// Images may be stored either in [imageUrl] or embedded by the admin rich
  /// text editor as an `<img>` element inside [questionText].
  List<String> get imageUrls {
    final urls = <String>[];

    void addUrl(String? value) {
      final url = value?.trim().replaceAll('&amp;', '&') ?? '';
      if (url.isNotEmpty && !urls.contains(url)) urls.add(url);
    }

    addUrl(imageUrl);
    final imagePattern = RegExp(
      r'''<img\b[^>]*\bsrc\s*=\s*["']([^"']+)["'][^>]*>''',
      caseSensitive: false,
    );
    for (final match in imagePattern.allMatches(questionText)) {
      addUrl(match.group(1));
    }
    return urls;
  }

  String get displayText => questionHtmlToPlainText(questionText);
  String get displayExplanation => questionHtmlToPlainText(explanation);
  String get displayCorrectAnswer => questionHtmlToPlainText(correctAnswerText);

  factory QuestionModel.fromJson(Map<String, dynamic> json) {
    final rawOptions = json['options'];
    final parsedOptions = <QuestionOption>[];
    if (rawOptions is List) {
      for (var i = 0; i < rawOptions.length; i++) {
        final option = rawOptions[i];
        if (option is Map) {
          final mapped = Map<String, dynamic>.from(option);
          final text =
              (mapped['text'] ?? mapped['value'] ?? '').toString().trim();
          if (text.isNotEmpty) {
            parsedOptions.add(QuestionOption(
              label:
                  (mapped['label'] ?? String.fromCharCode(65 + i)).toString(),
              text: text,
            ));
          }
        } else if (option != null && option.toString().trim().isNotEmpty) {
          parsedOptions.add(QuestionOption(
            label: String.fromCharCode(65 + i),
            text: option.toString().trim(),
          ));
        }
      }
    } else if (rawOptions is Map) {
      var index = 0;
      for (final entry in rawOptions.entries) {
        final text = entry.value?.toString().trim() ?? '';
        if (text.isNotEmpty) {
          parsedOptions.add(QuestionOption(
            label: entry.key.toString().isEmpty
                ? String.fromCharCode(65 + index)
                : entry.key.toString(),
            text: text,
          ));
        }
        index++;
      }
    }
    if (parsedOptions.isEmpty) {
      for (var i = 0; i < 4; i++) {
        final text =
            json['option_${String.fromCharCode(97 + i)}']?.toString().trim() ??
                '';
        if (text.isNotEmpty) {
          parsedOptions.add(QuestionOption(
            label: String.fromCharCode(65 + i),
            text: text,
          ));
        }
      }
    }
    return QuestionModel(
      id: json['_id']?.toString() ?? json['id']?.toString() ?? '',
      subject: json['subject']?.toString() ?? 'maths',
      classLevel: json['class_level']?.toString() ?? '10',
      topic: json['topic']?.toString() ?? '',
      questionText: json['question_text']?.toString() ?? '',
      qType: json['q_type']?.toString() ?? 'mcq',
      options: parsedOptions.isEmpty ? null : parsedOptions,
      correctIndex: (json['correct_index'] as num?)?.toInt(),
      correctAnswerText: json['correct_answer_text']?.toString(),
      explanation: json['explanation']?.toString(),
      positiveMarks: (json['positive_marks'] as num?)?.toDouble() ?? 1.0,
      negativeMarks: (json['negative_marks'] as num?)?.toDouble() ?? 0.25,
      difficulty: json['difficulty']?.toString() ?? 'medium',
      imageUrl: json['image_url']?.toString(),
      createdBy: json['created_by']?.toString(),
      createdAt: json['created_at']?.toString(),
      attempt: json['attempt'] is Map
          ? Map<String, dynamic>.from(json['attempt'] as Map)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      '_id': id,
      'subject': subject,
      'class_level': classLevel,
      'topic': topic,
      'question_text': questionText,
      'q_type': qType,
      'options': options?.map((e) => e.toJson()).toList(),
      'correct_index': correctIndex,
      'correct_answer_text': correctAnswerText,
      'explanation': explanation,
      'positive_marks': positiveMarks,
      'negative_marks': negativeMarks,
      'difficulty': difficulty,
      'image_url': imageUrl,
      'created_by': createdBy,
      'created_at': createdAt,
      'attempt': attempt,
    };
  }
}
