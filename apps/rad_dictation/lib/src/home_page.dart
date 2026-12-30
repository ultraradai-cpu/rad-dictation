import 'package:material_ui/material_ui.dart';
import 'package:rad_core/rad_core.dart';

import 'brand.dart';
import 'float_host.dart';
import 'float_page.dart';
import 'mic_page.dart';
import 'recovery_page.dart';
import 'report_page.dart';
import 'services.dart';
import 'setup_page.dart';
import 'theme.dart';
import 'ui.dart';
import 'words_page.dart';

/// What the list shows about one report.
class ReportSummary {
  ReportSummary({
    required this.id,
    required this.title,
    required this.preview,
    required this.changed,
    this.signedBy,
    this.unreadable = false,
  });

  final String id;

  /// Dictated into another program from the floating window, so never signed here.
  bool get typedElsewhere => id.startsWith('f-');

  /// The study, taken from the first sentence of the technique or findings.
  final String title;

  /// The start of the findings.
  final String preview;
  final DateTime changed;
  final String? signedBy;
  final bool unreadable;

  bool get signed => signedBy != null;

  static String _firstSentence(String text) {
    final t = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (t.isEmpty) return '';
    final m = RegExp(r'^(.+?[.:])(\s|$)').firstMatch(t);
    return m?.group(1) ?? t;
  }

  /// When the report was started, from its id (`r-20261201-101502`).
  static DateTime? startedFromId(String id) {
    final m = RegExp(r'^[rf]-(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})')
        .firstMatch(id);
    if (m == null) return null;
    final v = [for (var i = 1; i <= 6; i++) int.parse(m[i]!)];
    if (v[1] < 1 || v[1] > 12) return null;
    return DateTime(v[0], v[1], v[2], v[3], v[4], v[5]);
  }

  /// A short name for a report: the first sentence of the technique, or of
  /// the findings, without "was performed". Empty when there is no text.
  static String titleOf(Report r) {
    final technique = _firstSentence(r.text(Section.technique));
    final findings = r.text(Section.findings).trim().replaceAll(RegExp(r'\s+'), ' ');
    final title = technique.isNotEmpty ? technique : _firstSentence(findings);
    return title.replaceFirst(RegExp(r'\s+(was|were) performed\.?$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  static ReportSummary of(ReportStore store, String id) {
    final started = startedFromId(id) ?? DateTime.fromMillisecondsSinceEpoch(0);
    try {
      final r = store.load(id).report;
      final technique = _firstSentence(r.text(Section.technique));
      final findings = r
          .text(Section.findings)
          .trim()
          .replaceAll(RegExp(r'\s+'), ' ');
      var title = technique.isNotEmpty ? technique : _firstSentence(findings);
      title = title
          .replaceFirst(RegExp(r'\s+(was|were) performed\.?$'), '')
          .replaceFirst(RegExp(r'\.$'), '');
      return ReportSummary(
        id: id,
        title: title.isEmpty ? 'Empty report' : title,
        preview: technique.isNotEmpty
            ? findings
            : findings.substring(_firstSentence(findings).length).trim(),
        changed: r.events.isEmpty ? started : r.events.last.at.toLocal(),
        signedBy: r.signedBy,
      );
    } on Object {
      return ReportSummary(
        id: id,
        title: 'This report could not be opened',
        preview: '',
        changed: started,
        unreadable: true,
      );
    }
  }
}

/// The time format used in the report list. Public for tests.
abstract final class HomePageTimes {
  static String when(DateTime t, DateTime now) => _HomePageState.when(t, now);
}

enum _Filter { all, drafts, signed }

/// The list of reports, and the way into everything else.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.services});
  final AppServices services;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _search = TextEditingController();
  var _filter = _Filter.all;
  List<ReportSummary>? _reports;

  AppServices get s => widget.services;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  var _loadingMore = false;
  var _generation = 0;

  /// Reads the reports newest first, a batch at a time, so the screen shows
  /// today's reports at once even with years of reports on the computer.
  /// Each report is read once and then only again when its file changes.
  Future<void> _reload() async {
    final generation = ++_generation;
    DateTime started(String id) =>
        ReportSummary.startedFromId(id) ?? DateTime(0);
    final ids = s.store.list()
      ..sort((a, b) => started(b).compareTo(started(a)));
    final read = <ReportSummary>[];
    const batch = 150;
    for (var i = 0; i < ids.length || i == 0; i += batch) {
      for (final id in ids.skip(i).take(batch)) {
        read.add(s.summary(id, () => ReportSummary.of(s.store, id)));
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        _reports = [...read]..sort((a, b) => b.changed.compareTo(a.changed));
        _loadingMore = i + batch < ids.length;
      });
      if (i + batch >= ids.length) break;
      await Future<void>.delayed(Duration.zero);
    }
  }

  static String _dateWords(DateTime t, DateTime now) {
    final dd = _two(t.day), mm = _two(t.month);
    return '${t.day} ${_months[t.month - 1]} ${t.year} $dd-$mm-${t.year} $dd/$mm/${t.year} ${_group(t, now)}';
  }

  Future<void> _go(Widget page) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) _reload();
  }

  /// Starts a new report already filled with a normal template.
  void _startFrom(ReportTemplate t) {
    final id = s.newReportId();
    applyTemplate(s.store.create(id), t);
    _open(id);
  }

  /// The top of the home screen: counts that matter, and one-click starts.
  Widget _overview(List<ReportSummary> all, DateTime now) {
    final rad = context.rad;
    final drafts = all.where((r) => !r.signed && !r.typedElsewhere).length;
    final signedToday = all.where((r) => r.signed && _group(r.changed, now) == 'Today').length;
    final typed = all.where((r) => r.typedElsewhere).length;
    Widget tile(String label, int n, Color colour, {VoidCallback? onTap, Key? key}) => Expanded(
          child: InkWell(
            key: key,
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: BoxDecoration(
                color: rad.card,
                border: Border.all(color: rad.line),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(children: [
                Text('$n', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: n == 0 ? rad.muted : colour, fontFeatures: const [FontFeature.tabularFigures()])),
                const SizedBox(width: 12),
                Expanded(child: Text(label, style: TextStyle(fontSize: 13.5, color: rad.muted, height: 1.3))),
              ]),
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          tile('Drafts not signed', drafts, Theme.of(context).colorScheme.primary,
              key: const Key('tile-drafts'), onTap: () => setState(() => _filter = _Filter.drafts)),
          const SizedBox(width: 12),
          tile('Signed today', signedToday, rad.ok, key: const Key('tile-signed'), onTap: () => setState(() => _filter = _Filter.signed)),
          const SizedBox(width: 12),
          tile('Typed into another program', typed, rad.muted),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Muted('Start from a normal template', size: 13),
          const SizedBox(width: 12),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final t in s.templates) ...[
                  ActionChip(
                    key: Key('start-${t.id}'),
                    label: Text(t.name.replaceFirst(RegExp(r',\s*normal$'), ''), style: const TextStyle(fontSize: 12.5)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _startFrom(t),
                  ),
                  const SizedBox(width: 6),
                ],
              ]),
            ),
          ),
        ]),
      ],
    );
  }

  void _open(String id, {bool create = false}) =>
      _go(ReportPage(services: s, reportId: id, create: create));

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  static String _two(int v) => v.toString().padLeft(2, '0');

  /// "10:18" today, "Yesterday 10:18", else "1 Dec 10:18" (with the year if it is not this year).
  static String when(DateTime t, DateTime now) {
    final time = '${_two(t.hour)}:${_two(t.minute)}';
    final day = DateTime(t.year, t.month, t.day),
        today = DateTime(now.year, now.month, now.day);
    if (day == today) return time;
    if (day == today.subtract(const Duration(days: 1))) {
      return 'Yesterday $time';
    }
    return '${t.day} ${_months[t.month - 1]}${t.year == now.year ? '' : ' ${t.year}'} $time';
  }

  static String _group(DateTime t, DateTime now) {
    final day = DateTime(t.year, t.month, t.day),
        today = DateTime(now.year, now.month, now.day);
    if (day == today) return 'Today';
    if (day == today.subtract(const Duration(days: 1))) return 'Yesterday';
    if (today.difference(day).inDays < 7) return 'This week';
    return 'Earlier';
  }

  @override
  Widget build(BuildContext context) {
    final rad = context.rad;
    final ready = s.models.allInstalled;
    final all = _reports ?? const <ReportSummary>[];
    final q = _search.text.trim().toLowerCase();
    final shown = [
      for (final r in all)
        if ((_filter == _Filter.all ||
                (_filter == _Filter.signed && r.signed) ||
                (_filter == _Filter.drafts &&
                    !r.signed &&
                    !r.typedElsewhere)) &&
            (q.isEmpty ||
                '${r.title} ${r.preview} ${r.signedBy ?? ''} ${_dateWords(r.changed, DateTime.now())}'
                    .toLowerCase()
                    .contains(q)))
          r,
    ];
    final drafts = all.where((r) => !r.signed && !r.typedElsewhere).length;
    final now = DateTime.now();
    final narrow = MediaQuery.sizeOf(context).width < 1240;
    void openFloat() => _go(
      FloatPage(
        services: s,
        host: platformFloatHost(
          placement: () => s.settings.floatPlacement,
          onMoved: (layout, to) => s.settings.floatPlacement = s
              .settings
              .floatPlacement
              .moved(layout, to),
        ),
      ),
    );
    final links = <(String, void Function())>[
      ('Dictate into another program', openFloat),
      ('My words and macros', () => _go(WordsPage(services: s))),
      ('Microphone', () => _go(MicPage(services: s))),
      ('Speech models', () => _go(SetupPage(services: s))),
      ('Signing and recovery', () => _go(RecoveryKeyPage(services: s))),
    ];

    final rows = <Widget>[];
    String? group;
    for (final r in shown) {
      final g = _group(r.changed, now);
      if (g != group) {
        group = g;
        rows.add(
          Padding(
            padding: EdgeInsets.only(
              left: 12,
              top: rows.isEmpty ? 14 : 22,
              bottom: 6,
            ),
            child: Text(
              g,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: rad.muted,
              ),
            ),
          ),
        );
      }
      rows.add(
        TableLine(
          flex: const [6, 3, -150],
          minHeight: 60,
          onTap: r.unreadable ? null : () => _open(r.id),
          cells: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  r.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: r.unreadable
                        ? rad.critical
                        : (r.title == 'Empty report' ? rad.muted : null),
                  ),
                ),
                if (r.preview.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Muted(r.preview, maxLines: 1),
                ],
              ],
            ),
            r.signed
                ? Text(
                    'Signed · ${r.signedBy}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, color: rad.ok),
                  )
                : Text(
                    r.typedElsewhere ? 'Typed into another program' : 'Draft',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, color: rad.muted),
                  ),
            Text(
              when(r.changed, now),
              style: const TextStyle(
                fontSize: 13.5,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
    }

    return RadPage(
      title: const VaaniWordmark(),
      scroll: false,
      maxWidth: 1180,
      toolbarHeight: 70,
      actions: [
        if (narrow)
          PopupMenuButton<int>(
            key: const Key('more'),
            tooltip: 'More',
            onSelected: (i) => links[i].$2(),
            itemBuilder: (_) => [
              for (var i = 0; i < links.length; i++)
                PopupMenuItem(value: i, child: Text(links[i].$1)),
            ],
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text('More'),
            ),
          )
        else ...[
          OutlinedButton.icon(
            key: const Key('open-float'),
            onPressed: openFloat,
            icon: const Icon(Icons.picture_in_picture_alt_outlined, size: 18),
            label: const Text('Dictate into another program'),
          ),
          const SizedBox(width: 6),
          TextButton(
            key: const Key('open-words'),
            onPressed: () => _go(WordsPage(services: s)),
            child: const Text('My words and macros'),
          ),
          PopupMenuButton<int>(
            key: const Key('settings'),
            tooltip: 'Settings',
            onSelected: (i) => links[i].$2(),
            itemBuilder: (_) => [
              for (var i = 2; i < links.length; i++) PopupMenuItem(value: i, child: Text(links[i].$1)),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text('Settings', style: TextStyle(color: headerTheme().colorScheme.primary, fontWeight: FontWeight.w500)),
                Icon(Icons.arrow_drop_down, size: 20, color: headerTheme().colorScheme.primary),
              ]),
            ),
          ),
        ],
        const SizedBox(width: 12),
        FilledButton.icon(
          key: const Key('new-report'),
          onPressed: () => _open(s.newReportId(), create: true),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('New report'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final w in s.startupWarnings) ...[
            QuietNotice(w, warning: true),
            const SizedBox(height: 10),
          ],
          if (!s.settings.recoverySeen && all.isNotEmpty) ...[
            QuietNotice(
              'Save your recovery key. Without it, your reports cannot be opened after a Windows reset or on a new computer.',
              action: 'Show recovery key',
              onAction: () => _go(RecoveryKeyPage(services: s)),
            ),
            const SizedBox(height: 10),
          ],
          if (!ready) ...[
            QuietNotice(
              'The speech models are not installed. You can type reports now; dictation needs the models.',
              action: 'Install models',
              warning: true,
              onAction: () => _go(SetupPage(services: s)),
            ),
            const SizedBox(height: 16),
          ],
          _overview(all, now),
          const SizedBox(height: 22),
          Row(
            children: [
              const Text(
                'Reports',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 12),
              Muted('${all.length} in all, $drafts not signed', size: 13.5),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 280),
                    child: SizedBox(
                      height: 40,
                      child: TextField(
                        key: const Key('search'),
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 10,
                          ),
                          hintText: 'Search reports',
                          prefixIcon: const Icon(Icons.search, size: 18),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SegmentedButton<_Filter>(
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: const [
                  ButtonSegment(value: _Filter.all, label: Text('All')),
                  ButtonSegment(
                    value: _Filter.drafts,
                    label: Text('Not signed'),
                  ),
                  ButtonSegment(value: _Filter.signed, label: Text('Signed')),
                ],
                selected: {_filter},
                onSelectionChanged: (v) => setState(() => _filter = v.first),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const TableLine(
            header: true,
            flex: [6, 3, -150],
            cells: [Text('STUDY'), Text('STATUS'), Text('LAST CHANGED')],
          ),
          Expanded(
            child: _reports == null
                ? const SizedBox.shrink()
                : all.isEmpty
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 24, 12, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'No reports yet.',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Muted(
                          'Start one with "New report". It is saved as you dictate or type.',
                        ),
                      ],
                    ),
                  )
                : shown.isEmpty
                ? const Padding(
                    padding: EdgeInsets.fromLTRB(12, 24, 12, 0),
                    child: Muted('No report matches.'),
                  )
                : ListView(children: rows),
          ),
          if (_loadingMore)
            const Padding(
              padding: EdgeInsets.only(top: 8, left: 12),
              child: Muted('Reading older reports...'),
            ),
          const SizedBox(height: 12),
          Muted(
            'Microphone: ${s.settings.microphone?.label ?? 'Windows default'}   ·   Speech models: ${ready ? 'installed' : 'not installed'}   ·   Reports encrypted on this computer, nothing sent anywhere',
            size: 12,
          ),
        ],
      ),
    );
  }
}
