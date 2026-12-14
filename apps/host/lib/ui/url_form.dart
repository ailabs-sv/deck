import 'package:material_ui/material_ui.dart';

import '../deck_config.dart';

class UrlForm extends StatefulWidget {
  const UrlForm({super.key, this.current, required this.onPicked});

  /// Null when this makes a new button.
  final String? current;
  final ValueChanged<String> onPicked;

  @override
  State<UrlForm> createState() => _UrlFormState();
}

class _UrlFormState extends State<UrlForm> {
  late final _text = TextEditingController(text: widget.current);
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final url = normalizeUrl(_text.text);
    setState(() => _error = url == null ? 'Enter a web address such as github.com. Only http and https work.' : null);
    if (url == null) return;
    _text.text = url;
    if (url != widget.current) widget.onPicked(url);
  }

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: TextField(
            controller: _text,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(hintText: 'github.com', errorText: _error),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _submit(),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(onPressed: _submit, child: Text(widget.current == null ? 'Add' : 'Save')),
      ]);
}
