part of 'acessilia_local_widgets.dart';

// Slider acessível e validadores/formatadores de campo.
// Etapa 12: extraído de acessilia_local_widgets.dart sem mudar
// comportamento (mesma biblioteca via part).

/// Slider com valor em estado local: o rótulo visível, o balão de valor e o
/// valor anunciado atualizam na hora ao arrastar/teclar, sem esperar a tela
/// remota reconstruir com o novo valor.
class _AccessibleSlider extends StatefulWidget {
  const _AccessibleSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.unit,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String unit;
  final bool enabled;
  final ValueChanged<double>? onChanged;

  @override
  State<_AccessibleSlider> createState() => _AccessibleSliderState();
}

class _AccessibleSliderState extends State<_AccessibleSlider> {
  late double _value;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _value = widget.value.clamp(widget.min, widget.max);
  }

  @override
  void didUpdateWidget(_AccessibleSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Valor vindo da tela (ex.: preferência carregada) sincroniza, mas não
    // atropela o arrasto em andamento.
    if (!_dragging && widget.value != oldWidget.value) {
      _value = widget.value.clamp(widget.min, widget.max);
    }
  }

  String _valueText(double value) => '${value.round()}${widget.unit}';

  @override
  Widget build(BuildContext context) {
    final valueText = _valueText(_value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (widget.label.isNotEmpty)
          // Rótulo visível com o valor atual. Fora da semântica: o próprio
          // slider já anuncia nome + valor, sem leitura duplicada.
          ExcludeSemantics(
            child: Text(
              '${widget.label}: $valueText',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        // Nome acessível pelo próprio Slider: o `label` dele é o
        // rótulo semântico do nó do slider (e o texto do balão ao
        // arrastar). Envolver em Semantics(label:) criava um nó de
        // texto solto ao lado de um slider sem nome, e
        // MergeSemantics duplicava o valor. "Nome: valor" no label +
        // valor formatado no semanticFormatterCallback anunciam
        // nome, papel de slider e valor num nó só.
        VisibleFocusOutline(
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Slider(
              value: _value,
              min: widget.min,
              max: widget.max,
              divisions: widget.divisions,
              label: widget.label.isEmpty
                  ? valueText
                  : '${widget.label}: $valueText',
              semanticFormatterCallback: _valueText,
              onChangeStart: (_) => _dragging = true,
              onChangeEnd: (_) => _dragging = false,
              onChanged: widget.enabled && widget.onChanged != null
                  ? (next) {
                      setState(() => _value = next);
                      widget.onChanged!(next);
                    }
                  : null,
            ),
          ),
        ),
      ],
    );
  }
}

/// Data digitada/exibida: dia/mês/ano (aceita também ISO, que é como
/// algumas rotas mandam o valor inicial). Data inexistente
/// (31/02/2026) é inválida: o DateTime cru rolaria para março.
DateTime? _parseDateValue(String raw) {
  final text = raw.trim();
  final br = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text);
  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(text);
  final int day, month, year;
  if (br != null) {
    day = int.parse(br.group(1)!);
    month = int.parse(br.group(2)!);
    year = int.parse(br.group(3)!);
  } else if (iso != null) {
    year = int.parse(iso.group(1)!);
    month = int.parse(iso.group(2)!);
    day = int.parse(iso.group(3)!);
  } else {
    return null;
  }
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    return null;
  }
  return date;
}

String _formatDateValue(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/${date.year}';

/// Valor inicial de data para exibição: ISO vira dia/mês/ano; o que
/// não é data fica como veio (a validação aponta o erro).
String _displayDate(String raw) {
  final parsed = _parseDateValue(raw);
  return parsed == null ? raw : _formatDateValue(parsed);
}

bool _looksLikeUrl(String text) {
  final uri = Uri.tryParse(text.trim());
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}
