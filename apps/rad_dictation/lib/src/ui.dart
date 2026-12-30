/// The parts every screen is built from, so the screens look like one
/// program: the same frame, headings, table rows and notices.
///
/// Rules: every screen has the Contrast navy top bar; no decorative icons;
/// Contrast blue for the main action and the current selection; colour only
/// for real state (signed, to check, error); hairline dividers between rows.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// A full screen: a title bar with optional actions, and the content set
/// left-aligned up to [maxWidth] wide.
class RadPage extends StatelessWidget {
  const RadPage({super.key, required this.title, required this.child, this.actions = const [], this.maxWidth = 1040, this.scroll = true, this.toolbarHeight = 60});

  final Widget title;
  final Widget child;
  final List<Widget> actions;
  final double maxWidth;
  final double toolbarHeight;

  /// False when [child] scrolls by itself.
  final bool scroll;

  @override
  Widget build(BuildContext context) {
    final rad = context.rad;
    final body = Padding(padding: const EdgeInsets.fromLTRB(28, 20, 28, 28), child: child);
    return Scaffold(
      backgroundColor: rad.bar,
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(toolbarHeight),
        child: Theme(
          data: headerTheme(),
          child: AppBar(
            titleSpacing: 20,
            toolbarHeight: toolbarHeight,
            title: DefaultTextStyle.merge(style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white), child: title),
            actions: [...actions, const SizedBox(width: 16)],
          ),
        ),
      ),
      body: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: scroll ? SingleChildScrollView(child: body) : body,
        ),
      ),
    );
  }
}

/// One or two sentences under the title saying what the screen is for.
class PageIntro extends StatelessWidget {
  const PageIntro(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Text(text, style: TextStyle(fontSize: 14, height: 1.5, color: context.rad.muted)),
      );
}

/// A heading inside a screen.
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key, this.trailing, this.top = 28});
  final String text;
  final Widget? trailing;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: top, bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const Spacer(),
            ?trailing,
          ],
        ),
      );
}

/// A row of a table: cells with fixed proportions, a hairline underneath,
/// and a hover colour when it can be clicked.
class TableLine extends StatelessWidget {
  const TableLine({super.key, required this.cells, required this.flex, this.onTap, this.header = false, this.minHeight = 52});

  final List<Widget> cells;

  /// Share of the width for each cell; a negative number is a fixed width in pixels.
  final List<int> flex;
  final VoidCallback? onTap;
  final bool header;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final rad = context.rad;
    final row = Container(
      constraints: BoxConstraints(minHeight: header ? 34 : minHeight),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: rad.line))),
      child: Row(
        children: [
          for (var i = 0; i < cells.length; i++)
            flex[i] < 0
                ? SizedBox(width: -flex[i].toDouble(), child: _cell(context, cells[i]))
                : Expanded(flex: flex[i], child: _cell(context, cells[i])),
        ],
      ),
    );
    if (onTap == null) return row;
    return Material(color: Colors.transparent, child: InkWell(onTap: onTap, hoverColor: rad.soft.withValues(alpha: 0.45), child: row));
  }

  Widget _cell(BuildContext context, Widget child) => header
      ? DefaultTextStyle.merge(
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: context.rad.muted),
          child: Align(alignment: Alignment.centerLeft, child: child),
        )
      : Padding(padding: const EdgeInsets.only(right: 12), child: Align(alignment: Alignment.centerLeft, child: child));
}

/// A strip across the top of a screen for something that needs doing.
class QuietNotice extends StatelessWidget {
  const QuietNotice(this.text, {super.key, this.action, this.onAction, this.warning = false});
  final String text;
  final String? action;
  final VoidCallback? onAction;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final rad = context.rad;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 2, 6, 2),
      decoration: BoxDecoration(
        color: warning ? rad.reviewFill : rad.soft.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 14))),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    );
  }
}

/// Secondary text.
class Muted extends StatelessWidget {
  const Muted(this.text, {super.key, this.size = 13, this.maxLines});
  final String text;
  final double size;
  final int? maxLines;

  @override
  Widget build(BuildContext context) =>
      Text(text, maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis, style: TextStyle(fontSize: size, height: 1.4, color: context.rad.muted));
}

/// A technical message, hidden behind "Show details" so the screen says
/// what to do in plain words first.
class Details extends StatefulWidget {
  const Details(this.text, {super.key});
  final String text;

  @override
  State<Details> createState() => _DetailsState();
}

class _DetailsState extends State<Details> {
  var _open = false;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 32)),
            onPressed: () => setState(() => _open = !_open),
            child: Text(_open ? 'Hide details' : 'Show details'),
          ),
          if (_open) SelectableText(widget.text, style: TextStyle(fontSize: 12, color: context.rad.muted)),
        ],
      );
}

/// Copies [text] for pasting elsewhere, then empties the clipboard after
/// [keepFor] unless something else has been copied since. A report left on the
/// clipboard could be pasted into the wrong place hours later.
Future<void> copyForAWhile(String text, {Duration keepFor = const Duration(minutes: 2)}) async {
  await Clipboard.setData(ClipboardData(text: text));
  Timer(keepFor, () async {
    final now = await Clipboard.getData(Clipboard.kTextPlain);
    if (now?.text == text) await Clipboard.setData(const ClipboardData(text: ''));
  });
}

/// Shown when the second-opinion engine failed: the sentences were still
/// finished, but nothing compared them, so a doubtful word may not be marked.
String failedCheckNotice(int sentences) =>
    'The second check failed for $sentences sentence${sentences == 1 ? '' : 's'}. '
    'Doubtful words in ${sentences == 1 ? 'it' : 'them'} may not be marked, so read ${sentences == 1 ? 'it' : 'them'} carefully.';
