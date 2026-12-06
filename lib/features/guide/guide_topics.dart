import 'guide_knowledge.dart';

/// One entry in the Help sheet: a task and the steps to do it.
///
/// Topics are plain text built from the same registered knowledge the guide
/// already uses, so a step only exists for a control that is really wired up.
class GuideTopic {
  const GuideTopic({
    required this.id,
    required this.title,
    required this.summary,
    required this.sectionUid,
    required this.steps,
  });

  final String id;
  final String title;

  /// One line shown under the title in the Help sheet.
  final String summary;

  /// Sidebar section the task lives in.
  final String sectionUid;

  /// Ordered instructions, written as full sentences.
  final List<String> steps;
}

/// Builds the Help sheet contents for the sections this account can open.
class GuideTopics {
  GuideTopics._();

  static const String overviewId = 'what_each_part_does';

  static List<GuideTopic> all(Set<String> availableSections) {
    final topics = <GuideTopic>[overview(availableSections)];
    for (final workflow in GuideKnowledge.workflows) {
      if (!availableSections.contains(workflow.sectionUid)) continue;
      topics.add(_fromWorkflow(workflow));
    }
    return topics;
  }

  /// A short map of the app: what each section in the sidebar is for.
  static GuideTopic overview(Set<String> availableSections) {
    final steps = <String>[
      'The dashboard opens first. Pick a period there to change the money cards, and use the bell for low stock and expiring batches.',
    ];
    for (final uid in availableSections) {
      if (uid == 'overview') continue;
      steps.add(
        '${GuideKnowledge.sectionTitleFor(uid)} — ${GuideKnowledge.sectionPurposeFor(uid)}',
      );
    }
    return GuideTopic(
      id: overviewId,
      title: 'What each part of the app is for',
      summary: 'A quick map of the sections you can open.',
      sectionUid: 'overview',
      steps: steps,
    );
  }

  static GuideTopic _fromWorkflow(GuideWorkflow workflow) {
    final action = GuideKnowledge.action(workflow.actionId);
    final section = GuideKnowledge.sectionTitleFor(workflow.sectionUid);
    final steps = <String>[
      'Open $section. ${workflow.purpose}',
    ];
    for (final field in workflow.fields) {
      final optional =
          field.required ? '' : ' This one is optional, so you can skip it.';
      steps.add(
        '${field.title}: ${field.explanation} ${field.hint}$optional',
      );
    }
    if (action != null) {
      steps.add('Press ${action.title}. ${action.summary}');
      steps.add(action.consequences);
    } else {
      steps.add(
        'Confirm the form and read the message the app shows. Nothing is saved until the app confirms it.',
      );
    }
    return GuideTopic(
      id: workflow.id,
      title: workflow.title,
      summary: workflow.purpose,
      sectionUid: workflow.sectionUid,
      steps: steps,
    );
  }
}
