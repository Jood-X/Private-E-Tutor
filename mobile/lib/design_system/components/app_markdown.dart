import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:markdown/markdown.dart' as md;

import '../tokens/app_colors.dart';
import '../tokens/app_dimensions.dart';

/// The direction of [text] from its first strong character, or null for text without letters (numbers,
/// symbols, empty) so it follows the surrounding layout. Use it for free text a user typed, which can be English
/// inside the Arabic app or the other way round.
TextDirection? directionOf(String text) {
  final strong = _strong.firstMatch(text)?.group(0);
  if (strong == null) return null;
  return _rtl.hasMatch(strong) ? TextDirection.rtl : TextDirection.ltr;
}

final _rtl = RegExp(r'[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]');
final _strong = RegExp(r'[A-Za-z\u00C0-\u024F\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]');

/// Renders the Markdown subset teachers use in lesson notes (known limitation L13): headings, paragraphs, bold,
/// italic, inline code, bulleted and numbered lists, quotes, rules and links. Raw HTML is shown as text, never
/// interpreted; images show their description. Each block takes the direction of its own text, so an English
/// note reads left-to-right inside the Arabic app and vice versa.
class AppMarkdown extends StatefulWidget {
  const AppMarkdown({required this.data, required this.onTapLink, super.key});

  final String data;

  /// Called with a link's address; the caller decides whether and how to open it.
  final void Function(String href) onTapLink;

  @override
  State<AppMarkdown> createState() => _AppMarkdownState();
}

class _AppMarkdownState extends State<AppMarkdown> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final nodes = md.Document(extensionSet: md.ExtensionSet.commonMark).parse(widget.data);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final node in nodes) ..._block(context, node, depth: 0)],
    );
  }

  Iterable<Widget> _block(BuildContext context, md.Node node, {required int depth}) sync* {
    final textTheme = Theme.of(context).textTheme;
    if (node is md.Text) {
      yield _paragraph(context, [TextSpan(text: node.text)], textTheme.bodyLarge);
      return;
    }
    if (node is! md.Element) return;
    switch (node.tag) {
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        final style = switch (node.tag) {
          'h1' => textTheme.titleLarge,
          'h2' => textTheme.titleMedium,
          _ => textTheme.titleSmall,
        };
        yield Padding(
          padding: const EdgeInsets.only(top: AppSpacing.sm),
          child: Semantics(header: true, child: _paragraph(context, _inline(context, node.children), style)),
        );
      case 'p':
        yield _paragraph(context, _inline(context, node.children), textTheme.bodyLarge);
      case 'ul' || 'ol':
        final ordered = node.tag == 'ol';
        final start = int.tryParse(node.attributes['start'] ?? '') ?? 1;
        var index = 0;
        for (final item in node.children ?? const <md.Node>[]) {
          if (item is! md.Element || item.tag != 'li') continue;
          final marker = ordered ? '${start + index}.' : '•';
          index++;
          yield _listItem(context, marker, item, depth: depth);
        }
      case 'blockquote':
        yield Container(
          margin: const EdgeInsets.only(bottom: AppSpacing.sm),
          padding: const EdgeInsetsDirectional.only(start: AppSpacing.md),
          decoration: const BoxDecoration(
            border: BorderDirectional(start: BorderSide(color: AppColors.border, width: 3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final child in node.children ?? const <md.Node>[]) ..._block(context, child, depth: depth)],
          ),
        );
      case 'pre':
        yield Container(
          margin: const EdgeInsets.only(bottom: AppSpacing.sm),
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: const BoxDecoration(
            color: AppColors.surfaceMuted,
            borderRadius: BorderRadius.all(AppRadii.control),
          ),
          child: Text(
            node.textContent.trimRight(),
            textDirection: TextDirection.ltr,
            style: textTheme.bodyMedium?.copyWith(fontFamily: 'monospace'),
          ),
        );
      case 'hr':
        yield const Divider(height: AppSpacing.lg);
      default:
        yield _paragraph(context, _inline(context, node.children), textTheme.bodyLarge);
    }
  }

  Widget _listItem(BuildContext context, String marker, md.Element item, {required int depth}) {
    final textTheme = Theme.of(context).textTheme;
    final inline = <md.Node>[];
    final nested = <md.Node>[];
    for (final child in item.children ?? const <md.Node>[]) {
      if (child is md.Element &&
          (child.tag == 'ul' || child.tag == 'ol' || child.tag == 'pre' || child.tag == 'blockquote')) {
        nested.add(child);
      } else if (child is md.Element && child.tag == 'p') {
        inline.addAll(child.children ?? const <md.Node>[]);
      } else {
        inline.add(child);
      }
    }
    final plain = inline.map((node) => node.textContent).join();
    return Directionality(
      // The bullet sits on the side the item's own text starts from.
      textDirection: directionOf(plain) ?? Directionality.of(context),
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: AppSpacing.md * depth),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: AppSpacing.lg, child: ExcludeSemantics(child: Text(marker, style: textTheme.bodyLarge))),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _paragraph(context, _inline(context, inline), textTheme.bodyLarge),
                  for (final child in nested) ..._block(context, child, depth: depth + 1),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _paragraph(BuildContext context, List<InlineSpan> spans, TextStyle? style) {
    final plain = spans.map((span) => span.toPlainText()).join();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Text.rich(TextSpan(style: style, children: spans), textDirection: directionOf(plain)),
    );
  }

  List<InlineSpan> _inline(BuildContext context, List<md.Node>? nodes, {TextStyle style = const TextStyle()}) {
    final spans = <InlineSpan>[];
    for (final node in nodes ?? const <md.Node>[]) {
      if (node is md.Text) {
        spans.add(TextSpan(text: node.text, style: style));
        continue;
      }
      if (node is! md.Element) continue;
      switch (node.tag) {
        case 'strong':
          spans.addAll(_inline(context, node.children, style: style.copyWith(fontWeight: FontWeight.w700)));
        case 'em':
          spans.addAll(_inline(context, node.children, style: style.copyWith(fontStyle: FontStyle.italic)));
        case 'code':
          spans.add(
            TextSpan(
              text: node.textContent,
              style: style.copyWith(fontFamily: 'monospace', backgroundColor: AppColors.surfaceMuted),
            ),
          );
        case 'br':
          spans.add(const TextSpan(text: '\n'));
        case 'a':
          final href = node.attributes['href'] ?? '';
          final recognizer = TapGestureRecognizer()..onTap = () => widget.onTapLink(href);
          _recognizers.add(recognizer);
          spans.add(
            TextSpan(
              text: node.textContent,
              recognizer: recognizer,
              style: style.copyWith(color: AppColors.primary, decoration: TextDecoration.underline),
            ),
          );
        case 'img':
          spans.add(TextSpan(text: node.attributes['alt'] ?? '', style: style));
        default:
          spans.addAll(_inline(context, node.children, style: style));
      }
    }
    return spans;
  }
}
