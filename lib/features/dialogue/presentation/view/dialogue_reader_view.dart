import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ingrain/app/theme/app_colors.dart';
import 'package:ingrain/features/content/domain/content_item.dart';
import 'package:ingrain/features/dialogue/data/reading_bookmark_repository.dart';
import 'package:ingrain/features/dialogue/domain/dialogue.dart';
import 'package:ingrain/features/dialogue/presentation/viewmodel/dialogue_providers.dart';
import 'package:ingrain/features/dialogue/presentation/widgets/dialogue_token_row.dart';
import 'package:ingrain/features/dialogue/presentation/widgets/speaker_label.dart';
import 'package:ingrain/features/immersion/domain/immersion_session.dart';
import 'package:ingrain/features/immersion/presentation/view/immersion_session_scope.dart';
import 'package:ingrain/features/sentence_mining/presentation/view/sentence_save_sheet.dart';
import 'package:ingrain/features/sentence_mining/presentation/viewmodel/sentence_mining_view_model.dart';
import 'package:ingrain/features/srs/presentation/viewmodel/review_view_model.dart';
import 'package:ingrain/features/vocabulary/domain/dictionary_index.dart';
import 'package:ingrain/features/vocabulary/presentation/view/vocabulary_lookup_sheet.dart';
import 'package:ingrain/features/vocabulary/presentation/view/vocabulary_save_sheet.dart';
import 'package:ingrain/features/vocabulary/presentation/viewmodel/vocabulary_view_model.dart';
import 'package:ingrain/features/settings/presentation/viewmodel/settings_view_model.dart';
import 'package:ingrain/shared/widgets/colorful.dart';
import 'package:url_launcher/url_launcher.dart';

class DialogueReaderView extends ConsumerStatefulWidget {
  final String dialogueId;

  const DialogueReaderView({super.key, required this.dialogueId});

  @override
  ConsumerState<DialogueReaderView> createState() => _DialogueReaderViewState();
}

class _DialogueReaderViewState extends ConsumerState<DialogueReaderView> {
  /// Kana over kanji, and the translation under each line the author wrote
  /// one for. Both are off until asked for.
  bool _showFurigana = false;
  bool _showTranslation = false;

  final ScrollController _scroll = ScrollController();
  final Map<int, GlobalKey> _paragraphKeys = {};

  /// The "Continue reading" button was used or closed this visit.
  bool _continueDismissed = false;

  String get dialogueId => widget.dialogueId;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  GlobalKey _keyFor(int index) =>
      _paragraphKeys.putIfAbsent(index, GlobalKey.new);

  /// The paragraph at the top of the screen: what "here" means for a
  /// bookmark.
  int _currentParagraph() {
    if (!_scroll.hasClients) return 0;
    // Below the pinned reading options bar.
    final top = _scroll.position.pixels + _ReaderOptionsBar.barHeight;
    var current = 0;
    double? best;
    for (final MapEntry(key: index, value: key) in _paragraphKeys.entries) {
      final box = key.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final offset = RenderAbstractViewport.of(box)
          .getOffsetToReveal(box, 0)
          .offset;
      // The last paragraph starting at or above the top edge, or the first
      // one below it when the screen starts mid-paragraph.
      final bottom = offset + box.size.height;
      if (bottom > top && (best == null || offset < best)) {
        best = offset;
        current = index;
      }
    }
    return current;
  }

  /// Scrolls to paragraph [index]. Paragraphs far away are not built yet, so
  /// jump to where it should be from the heights of those that are, and
  /// repeat a frame later until it can be shown exactly.
  void _goTo(int index, {int attemptsLeft = 8}) {
    if (!mounted || !_scroll.hasClients) return;
    final built = _paragraphKeys[index]?.currentContext;
    if (built != null) {
      Scrollable.ensureVisible(
        built,
        alignment: 0.08,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
      return;
    }
    if (attemptsLeft == 0) return;
    int? nearest;
    double? nearestOffset;
    var heights = 0.0;
    var count = 0;
    for (final MapEntry(key: i, value: key) in _paragraphKeys.entries) {
      final box = key.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final offset = RenderAbstractViewport.of(box)
          .getOffsetToReveal(box, 0)
          .offset;
      heights += box.size.height + 6;
      count++;
      if (nearestOffset == null ||
          (i - index).abs() < (nearest! - index).abs()) {
        nearest = i;
        nearestOffset = offset;
      }
    }
    final average = count == 0 ? 80.0 : heights / count;
    final double target = nearest == null
        ? index * average
        : nearestOffset! + (index - nearest) * average;
    _scroll.jumpTo(target.clamp(0.0, _scroll.position.maxScrollExtent));
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _goTo(index, attemptsLeft: attemptsLeft - 1),
    );
  }

  Future<void> _saveBookmark(int paragraph) async {
    final messenger = ScaffoldMessenger.of(context);
    final container = ref.container;
    await container
        .read(readingBookmarkRepositoryProvider)
        .set(dialogueId, paragraph);
    container.invalidate(readingBookmarkProvider(dialogueId));
    if (!mounted) return;
    setState(() => _continueDismissed = true);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Bookmarked paragraph ${paragraph + 1}. Open the bookmark to come '
          'back here.',
        ),
      ),
    );
  }

  /// No bookmark yet: bookmark the paragraph on screen. Otherwise offer to
  /// go to it, move it here, or remove it.
  Future<void> _onBookmark(int? bookmark) async {
    final here = _currentParagraph();
    if (bookmark == null) return _saveBookmark(here);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.bookmark),
              title: const Text('Go to bookmark'),
              subtitle: Text('Paragraph ${bookmark + 1}'),
              onTap: () => Navigator.of(sheetContext).pop('go'),
            ),
            if (here != bookmark)
              ListTile(
                leading: const Icon(Icons.bookmark_add_outlined),
                title: const Text('Move bookmark here'),
                subtitle: Text('Paragraph ${here + 1}'),
                onTap: () => Navigator.of(sheetContext).pop('move'),
              ),
            ListTile(
              leading: const Icon(Icons.bookmark_remove_outlined),
              title: const Text('Remove bookmark'),
              onTap: () => Navigator.of(sheetContext).pop('remove'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'go':
        setState(() => _continueDismissed = true);
        _goTo(bookmark);
      case 'move':
        await _saveBookmark(here);
      case 'remove':
        final container = ref.container;
        await container
            .read(readingBookmarkRepositoryProvider)
            .remove(dialogueId);
        container.invalidate(readingBookmarkProvider(dialogueId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final dialogueAsync = ref.watch(
      dialogueReaderViewModelProvider(dialogueId),
    );
    final settings = ref.watch(settingsViewModelProvider).settings;
    final dictionary = ref.watch(dictionaryProvider).value;
    final showRomaji = settings?.showRomaji ?? false;
    final isCached = ref.read(dialogueRepositoryProvider).isShowingCachedCopy;
    final isBook = dialogueAsync.asData?.value.kind == DialogueKind.book;
    final bookmark = isBook
        ? ref.watch(readingBookmarkProvider(dialogueId)).value
        : null;

    return Scaffold(
      appBar: AppBar(
        title: dialogueAsync.asData == null
            ? const Text('Dialogue')
            : Text(dialogueAsync.asData!.value.title),
        actions: [
          if (isBook)
            IconButton(
              tooltip: bookmark == null
                  ? 'Bookmark this page'
                  : 'Your bookmark (paragraph ${bookmark + 1})',
              icon: Icon(
                bookmark == null ? Icons.bookmark_border : Icons.bookmark,
                color: bookmark == null ? null : AppColors.primaryMain,
              ),
              onPressed: () => _onBookmark(bookmark),
            ),
          if (dialogueAsync.asData?.value.source.url != null)
            IconButton(
              tooltip: 'Open source',
              icon: const Icon(Icons.open_in_new),
              onPressed: () =>
                  _openSource(context, dialogueAsync.asData!.value.source.url!),
            ),
        ],
      ),
      body: dialogueAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Could not load this dialogue'),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => ref
                    .read(dialogueReaderViewModelProvider(dialogueId).notifier)
                    .refresh(),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
        data: (dialogue) => ImmersionSessionScope(
          // Reading counts as immersion while the dialogue is open.
          sourceId: 'dialogue:${dialogue.id}',
          sourceTitle: dialogue.title,
          activityType: ActivityType.reading,
          child: Column(
            children: [
              if (isCached) const _CachedDialogueNotice(),
              Expanded(
                child: Stack(
                  children: [
                    CustomScrollView(
                      controller: _scroll,
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                          sliver: SliverToBoxAdapter(
                            child: dialogue.kind == DialogueKind.book
                                ? _BookHeader(
                                    dialogue: dialogue,
                                    onOpenSource: dialogue.source.url == null
                                        ? null
                                        : () => _openSource(
                                            context,
                                            dialogue.source.url!,
                                          ),
                                  )
                                : _DialogueHeader(dialogue: dialogue),
                          ),
                        ),
                        // Stays under the app bar while the lines scroll past.
                        SliverPersistentHeader(
                          pinned: true,
                          delegate: _ReaderOptionsBar(
                            showRomaji: showRomaji,
                            showFurigana: _showFurigana,
                            showTranslation: _showTranslation,
                            hasTranslation: dialogue.lines.any(
                              (l) => l.translation != null,
                            ),
                            onFurigana: () =>
                                setState(() => _showFurigana = !_showFurigana),
                            onRomaji: () => ref
                                .read(settingsViewModelProvider.notifier)
                                .setShowRomaji(!showRomaji),
                            onTranslation: () => setState(
                              () => _showTranslation = !_showTranslation,
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                          sliver: SliverList.separated(
                            itemCount: dialogue.lines.length,
                            separatorBuilder: (_, _) => SizedBox(
                              height: dialogue.kind == DialogueKind.book
                                  ? 6
                                  : 12,
                            ),
                            itemBuilder: (context, index) {
                              final line = dialogue.lines[index];
                              if (dialogue.kind == DialogueKind.book) {
                                return _BookParagraph(
                                  key: _keyFor(index),
                                  bookmarked: index == bookmark,
                                  line: line,
                                  showRomaji: showRomaji,
                                  showFurigana: _showFurigana,
                                  showTranslation: _showTranslation,
                                  dictionary: dictionary,
                                  onTokenTap: (token) => _openLookup(
                                    context,
                                    ref,
                                    dialogue,
                                    line,
                                    token,
                                  ),
                                  onMine: () =>
                                      _mineLine(context, ref, dialogue, line),
                                );
                              }
                              return _DialogueLineCard(
                                dialogue: dialogue,
                                line: line,
                                showRomaji: showRomaji,
                                showFurigana: _showFurigana,
                                showTranslation: _showTranslation,
                                dictionary: dictionary,
                                onTokenTap: (token) => _openLookup(
                                  context,
                                  ref,
                                  dialogue,
                                  line,
                                  token,
                                ),
                                onMine: () =>
                                    _mineLine(context, ref, dialogue, line),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                    if (isBook &&
                        bookmark != null &&
                        bookmark > 0 &&
                        !_continueDismissed)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 16,
                        child: Center(
                          child: _ContinueReading(
                            paragraph: bookmark,
                            onContinue: () {
                              setState(() => _continueDismissed = true);
                              _goTo(bookmark);
                            },
                            onDismiss: () =>
                                setState(() => _continueDismissed = true),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openLookup(
    BuildContext context,
    WidgetRef ref,
    Dialogue dialogue,
    DialogueLine line,
    DialogueToken token,
  ) async {
    final dictionary = await ref.read(dictionaryProvider.future);
    final entry = dictionary.lookup(token.surface);
    final repository = ref.read(vocabularyRepositoryProvider);
    final alreadySaved = await repository.findByWord(token.surface) != null;
    if (!context.mounted) return;

    final shouldSave = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => VocabularyLookupSheet(
        word: token.surface,
        entry: entry,
        reading: token.reading,
        contextLabel: SentenceMiningViewModel.contextForDialogue(
          dialogue.lines,
          line.index,
        ),
        alreadySaved: alreadySaved,
        onSave: () => Navigator.of(sheetContext).pop(true),
      ),
    );
    if (shouldSave != true || !context.mounted) return;

    final request = await showModalBottomSheet<VocabularySaveRequest>(
      context: context,
      isScrollControlled: true,
      builder: (_) => VocabularySaveSheet(
        title: 'Save word',
        word: token.surface,
        reading: token.reading ?? entry?.reading,
        meaning: entry?.primaryMeaning,
        pos: entry?.pos,
        contextLabel: SentenceMiningViewModel.contextForDialogue(
          dialogue.lines,
          line.index,
        ),
      ),
    );
    if (request == null || !context.mounted) return;
    await ref
        .read(vocabularyViewModelProvider.notifier)
        .saveWord(
          word: request.word,
          reading: request.reading,
          meaning: request.meaning,
          pos: request.pos,
          deckId: request.deckId,
          sourceType: SourceType.dialogue,
          sourceId: dialogue.id,
          sourceTitle: dialogue.title,
          contextSentence: SentenceMiningViewModel.contextForDialogue(
            dialogue.lines,
            line.index,
          ),
        );
    ref.invalidate(dueCountProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Word saved for review')));
    }
  }

  Future<void> _mineLine(
    BuildContext context,
    WidgetRef ref,
    Dialogue dialogue,
    DialogueLine line,
  ) async {
    final contextLabel = SentenceMiningViewModel.contextForDialogue(
      dialogue.lines,
      line.index,
    );
    final request = await showModalBottomSheet<SentenceSaveRequest>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SentenceSaveSheet(
        title: 'Mine sentence',
        japanese: line.text,
        contextLabel: contextLabel,
      ),
    );
    if (request == null || !context.mounted) return;
    final saved = await ref
        .read(sentenceMiningViewModelProvider.notifier)
        .saveFromDialogue(
          dialogueId: dialogue.id,
          dialogueTitle: dialogue.title,
          line: line,
          lines: dialogue.lines,
          translation: request.translation,
          explanation: request.explanation,
        );
    ref.invalidate(dueCountProvider);
    if (saved != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sentence saved for review')),
      );
    }
  }

  static Future<void> _openSource(
    BuildContext context,
    String sourceUrl,
  ) async {
    var launched = false;
    try {
      launched = await launchUrl(
        Uri.parse(sourceUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      launched = false;
    }
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open source page')),
      );
    }
  }
}

/// Title, level and cast on the hero gradient.
class _DialogueHeader extends StatelessWidget {
  final Dialogue dialogue;

  const _DialogueHeader({required this.dialogue});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isStory = dialogue.kind == DialogueKind.story;
    return GradientPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: isStory ? AppColors.story : AppColors.dialogue,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  isStory ? Icons.menu_book : Icons.forum,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  dialogue.title,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Pill(label: dialogue.level, color: Colors.white),
              Pill(
                label: '${dialogue.lines.length} lines',
                color: Colors.white,
              ),
              for (final speaker in dialogue.speakers)
                Pill(
                  label: speaker,
                  color: speakerColor(speaker, dialogue.speakers),
                  solid: true,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Tap a word to look it up. Bookmark a line to review it later.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: Colors.white.withValues(alpha: 0.9),
            ),
          ),
        ],
      ),
    );
  }
}

/// One line as a chat bubble in its speaker's colour. Speakers alternate
/// sides; a line with no speaker (a story) spans the full width.
class _DialogueLineCard extends StatelessWidget {
  final Dialogue dialogue;
  final DialogueLine line;
  final bool showRomaji;
  final bool showFurigana;
  final bool showTranslation;
  final DictionaryIndex? dictionary;
  final ValueChanged<DialogueToken> onTokenTap;
  final VoidCallback onMine;

  const _DialogueLineCard({
    required this.dialogue,
    required this.line,
    required this.showRomaji,
    required this.showFurigana,
    required this.showTranslation,
    required this.dictionary,
    required this.onTokenTap,
    required this.onMine,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final speaker = line.speaker;
    final color = speaker == null
        ? AppColors.primaryMain
        : speakerColor(speaker, dialogue.speakers);
    final onRight = speaker != null && dialogue.speakers.indexOf(speaker).isOdd;

    final bubble = TintedSurface(
      color: color,
      alpha: 0.12,
      radius: 18,
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (speaker != null)
            SpeakerLabel(speaker: speaker, speakers: dialogue.speakers),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: DialogueTokenRow(
                  line: line,
                  showRomaji: showRomaji,
                  showFurigana: showFurigana,
                  fallbackReading: (surface) =>
                      dictionary?.match(surface)?.reading,
                  onTokenTap: onTokenTap,
                ),
              ),
              IconButton(
                tooltip: 'Mine sentence',
                icon: const Icon(Icons.bookmark_add_outlined),
                color: color,
                onPressed: onMine,
              ),
            ],
          ),
          if (showRomaji && line.romaji != null)
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 10),
              child: Text(line.romaji!, style: theme.textTheme.bodySmall),
            ),
          if (showTranslation && line.translation != null)
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 10),
              child: Text(
                line.translation!,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontStyle: FontStyle.italic,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.75),
                ),
              ),
            ),
        ],
      ),
    );

    if (speaker == null) return bubble;
    return Align(
      alignment: onRight ? Alignment.centerRight : Alignment.centerLeft,
      child: FractionallySizedBox(widthFactor: 0.88, child: bubble),
    );
  }
}

class _CachedDialogueNotice extends StatelessWidget {
  const _CachedDialogueNotice();

  @override
  Widget build(BuildContext context) => const MaterialBanner(
    content: Text('Showing cached copy'),
    leading: Icon(Icons.cloud_off_outlined),
    actions: [SizedBox.shrink()],
  );
}

/// The romaji and translation switches, pinned under the app bar.
class _ReaderOptionsBar extends SliverPersistentHeaderDelegate {
  final bool showRomaji;
  final bool showFurigana;
  final bool showTranslation;
  final bool hasTranslation;
  final VoidCallback onFurigana;
  final VoidCallback onRomaji;
  final VoidCallback onTranslation;

  const _ReaderOptionsBar({
    required this.showRomaji,
    required this.showFurigana,
    required this.showTranslation,
    required this.hasTranslation,
    required this.onFurigana,
    required this.onRomaji,
    required this.onTranslation,
  });

  static const _height = 52.0;

  /// How much of the screen top the bar covers once pinned.
  static const barHeight = _height;

  @override
  double get minExtent => _height;

  @override
  double get maxExtent => _height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final theme = Theme.of(context);
    return Material(
      color: theme.scaffoldBackgroundColor,
      elevation: overlapsContent ? 2 : 0,
      child: SizedBox(
        height: _height,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              FilterChip(
                avatar: const Icon(Icons.text_fields, size: 18),
                label: const Text('Furigana'),
                selected: showFurigana,
                onSelected: (_) => onFurigana(),
              ),
              const SizedBox(width: 8),
              FilterChip(
                avatar: const Icon(Icons.translate, size: 18),
                label: const Text('Romaji'),
                selected: showRomaji,
                onSelected: (_) => onRomaji(),
              ),
              // Only when the author wrote a translation for some line.
              if (hasTranslation) ...[
                const SizedBox(width: 8),
                FilterChip(
                  avatar: const Icon(Icons.subtitles_outlined, size: 18),
                  label: Text(
                    showTranslation ? 'Hide translation' : 'See translation',
                  ),
                  selected: showTranslation,
                  onSelected: (_) => onTranslation(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(_ReaderOptionsBar old) =>
      old.showRomaji != showRomaji ||
      old.showFurigana != showFurigana ||
      old.showTranslation != showTranslation ||
      old.hasTranslation != hasTranslation;
}

/// A book's details, shown before its text: what it is, who wrote the
/// original, and where it came from.
class _BookHeader extends StatelessWidget {
  final Dialogue dialogue;
  final VoidCallback? onOpenSource;

  const _BookHeader({required this.dialogue, this.onOpenSource});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final book = dialogue.book;
    final byline = [
      if (book != null) book.author,
      if (book?.originalYear != null) '${book!.originalYear}',
    ].join('  ·  ');
    return Card(
      margin: EdgeInsets.zero,
      color: AppColors.book.withValues(alpha: 0.1),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconBadge(
                  color: AppColors.book,
                  icon: Icons.auto_stories,
                  size: 52,
                  solid: true,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(dialogue.title, style: theme.textTheme.titleLarge),
                      if (byline.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(byline, style: theme.textTheme.bodyMedium),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Pill(label: dialogue.level, color: AppColors.book, solid: true),
                Pill(
                  label: '${dialogue.lines.length} lines',
                  color: AppColors.book,
                ),
                const Pill(
                  label: 'Adapted for learners',
                  color: AppColors.book,
                ),
              ],
            ),
            if (book?.summary != null) ...[
              const SizedBox(height: 12),
              Text(
                book!.summary!,
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
              ),
            ],
            if (book?.originalTitle != null) ...[
              const SizedBox(height: 10),
              Text(
                'Original: ${book!.originalTitle}',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (dialogue.source.attribution != null) ...[
              const SizedBox(height: 4),
              Text(
                dialogue.source.attribution!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                ),
              ),
            ],
            if (onOpenSource != null) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: onOpenSource,
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('View the original'),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              'Tap a word to look it up, or save a paragraph to your '
              'flashcards. The bookmark at the top keeps your place.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// One line of a book as running text, not a chat bubble.
class _BookParagraph extends StatelessWidget {
  final DialogueLine line;
  final bool showRomaji;
  final bool showFurigana;
  final bool showTranslation;
  final DictionaryIndex? dictionary;
  final ValueChanged<DialogueToken> onTokenTap;
  final VoidCallback onMine;

  /// Where the learner's reading bookmark is.
  final bool bookmarked;

  const _BookParagraph({
    super.key,
    this.bookmarked = false,
    required this.line,
    required this.showRomaji,
    required this.showFurigana,
    required this.showTranslation,
    required this.dictionary,
    required this.onTokenTap,
    required this.onMine,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: EdgeInsets.fromLTRB(bookmarked ? 8 : 0, 4, 0, 4),
      decoration: bookmarked
          ? BoxDecoration(
              color: AppColors.primaryMain.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(10),
              border: const Border(
                left: BorderSide(color: AppColors.primaryMain, width: 3),
              ),
            )
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (bookmarked)
            const Padding(
              padding: EdgeInsets.only(right: 6, top: 2),
              child: Icon(
                Icons.bookmark,
                size: 18,
                color: AppColors.primaryMain,
                semanticLabel: 'Your bookmark',
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DialogueTokenRow(
                  line: line,
                  showRomaji: showRomaji,
                  showFurigana: showFurigana,
                  spacing: 1,
                  fallbackReading: (surface) =>
                      dictionary?.match(surface)?.reading,
                  onTokenTap: onTokenTap,
                ),
                if (showRomaji && line.romaji != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(line.romaji!, style: theme.textTheme.bodySmall),
                  ),
                if (showTranslation && line.translation != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      line.translation!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontStyle: FontStyle.italic,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.75,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Save to flashcards',
            icon: const Icon(Icons.add_card_outlined),
            color: AppColors.book,
            onPressed: onMine,
          ),
        ],
      ),
    );
  }
}

/// "Continue reading": back to the bookmark when a book is opened again.
class _ContinueReading extends StatelessWidget {
  final int paragraph;
  final VoidCallback onContinue;
  final VoidCallback onDismiss;

  const _ContinueReading({
    required this.paragraph,
    required this.onContinue,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primaryMain,
      elevation: 4,
      borderRadius: BorderRadius.circular(28),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 4, 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton.icon(
              onPressed: onContinue,
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              icon: const Icon(Icons.bookmark),
              label: Text('Continue reading · paragraph ${paragraph + 1}'),
            ),
            IconButton(
              tooltip: 'Start from the top',
              onPressed: onDismiss,
              icon: const Icon(Icons.close, color: Colors.white, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}
