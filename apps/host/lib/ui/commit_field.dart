import 'package:material_ui/material_ui.dart';

/// A text field for a name that can't be empty. Reports each valid change
/// while typing, and the end of typing on Return or when focus leaves.
class CommitField extends StatefulWidget {
  const CommitField({
    super.key,
    required this.value,
    required this.onTyping,
    required this.onDone,
    required this.semanticLabel,
    this.focusNode,
    this.style,
    this.textAlign = TextAlign.start,
    this.decoration = const InputDecoration(),
  });

  final String value;
  final ValueChanged<String> onTyping;
  final VoidCallback onDone;
  final String semanticLabel;
  final FocusNode? focusNode;
  final TextStyle? style;
  final TextAlign textAlign;
  final InputDecoration decoration;

  @override
  State<CommitField> createState() => _CommitFieldState();
}

class _CommitFieldState extends State<CommitField> {
  late final _text = TextEditingController(text: widget.value);
  late final FocusNode _focus = widget.focusNode ?? FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  @override
  void didUpdateWidget(CommitField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus) _text.text = widget.value;
  }

  @override
  void dispose() {
    _focus.removeListener(_focusChanged);
    if (widget.focusNode == null) _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _focusChanged() {
    if (_focus.hasFocus) return;
    _text.text = widget.value; // Brings the old name back if it was cleared.
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: widget.semanticLabel,
        child: TextField(
          controller: _text,
          focusNode: _focus,
          style: widget.style,
          textAlign: widget.textAlign,
          maxLength: 60,
          buildCounter: (_, {required currentLength, required isFocused, required maxLength}) => null,
          decoration: widget.decoration,
          onChanged: (text) {
            if (text.trim().isNotEmpty) widget.onTyping(text.trim());
          },
          onSubmitted: (_) => widget.onDone(),
        ),
      );
}
