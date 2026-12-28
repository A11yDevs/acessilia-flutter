import '../data/repositories/material_repository.dart';

/// Diff de verdade entre duas versões de material (etapa 11).
///
/// Antes a rota respondia 200 com "Diff functionality to be
/// implemented". Agora: metadados sempre comparados (nome, tipo,
/// tamanho, SHA-256, tipo de versão) e, quando as duas versões têm
/// texto acessível (HTML processado ou arquivo de texto), diff de
/// linhas por LCS com contagens e unified diff. Versão binária sem
/// texto (PDF original) declara `textAvailable: false` em vez de
/// inventar conteúdo.
class MaterialDiffService {
  const MaterialDiffService();

  static const int maxLinesPerSide = 2000;
  static const int maxUnifiedLines = 1000;

  Map<String, Object?> diff({
    required MaterialVersion from,
    required MaterialVersion to,
    String? fromText,
    String? toText,
  }) {
    final metadataChanges = <Map<String, Object?>>[
      if (from.originalFilename != to.originalFilename)
        {
          'field': 'originalFilename',
          'from': from.originalFilename,
          'to': to.originalFilename,
        },
      if (from.mimeType != to.mimeType)
        {'field': 'mimeType', 'from': from.mimeType, 'to': to.mimeType},
      if (from.fileSizeBytes != to.fileSizeBytes)
        {
          'field': 'fileSizeBytes',
          'from': from.fileSizeBytes,
          'to': to.fileSizeBytes,
        },
      if (from.sha256Hash != to.sha256Hash)
        {'field': 'sha256Hash', 'from': from.sha256Hash, 'to': to.sha256Hash},
      if (from.versionType != to.versionType)
        {
          'field': 'versionType',
          'from': from.versionType,
          'to': to.versionType,
        },
    ];

    final textAvailable = fromText != null && toText != null;
    var added = 0;
    var removed = 0;
    var unchanged = 0;
    var truncated = false;
    final changes = <Map<String, Object?>>[];
    var unified = '';

    if (textAvailable) {
      var fromLines = textToLines(fromText);
      var toLines = textToLines(toText);
      if (fromLines.length > maxLinesPerSide ||
          toLines.length > maxLinesPerSide) {
        truncated = true;
        fromLines = fromLines.take(maxLinesPerSide).toList();
        toLines = toLines.take(maxLinesPerSide).toList();
      }
      final ops = _lineOps(fromLines, toLines);
      final unifiedLines = <String>[
        '--- versão ${from.versionNumber}',
        '+++ versão ${to.versionNumber}',
      ];
      for (final op in ops) {
        switch (op.type) {
          case 'added':
            added++;
            changes.add({
              'type': 'added',
              'toLine': op.toLine,
              'text': op.text,
            });
            unifiedLines.add('+${op.text}');
          case 'removed':
            removed++;
            changes.add({
              'type': 'removed',
              'fromLine': op.fromLine,
              'text': op.text,
            });
            unifiedLines.add('-${op.text}');
          default:
            unchanged++;
            unifiedLines.add(' ${op.text}');
        }
      }
      if (unifiedLines.length > maxUnifiedLines) {
        truncated = true;
        unified =
            '${unifiedLines.take(maxUnifiedLines).join('\n')}\n'
            '… (diff truncado; veja changes e summary)';
      } else {
        unified = unifiedLines.join('\n');
      }
    }

    final identical = metadataChanges.isEmpty &&
        (!textAvailable || (added == 0 && removed == 0));
    return {
      'identical': identical,
      'textAvailable': textAvailable,
      'truncated': truncated,
      'summary': {
        'addedLines': added,
        'removedLines': removed,
        'unchangedLines': unchanged,
        'metadataChanges': metadataChanges.length,
      },
      'metadataChanges': metadataChanges,
      'changes': changes,
      'diff': textAvailable
          ? unified
          : 'Texto não disponível para uma das versões '
              '(arquivo binário); compare os metadados em '
              'metadataChanges.',
    };
  }

  /// HTML processado ou texto puro -> linhas comparáveis: tags
  /// viram quebra, entidades básicas são decodificadas e linhas
  /// vazias somem, para o diff falar do conteúdo, não da marcação.
  static List<String> textToLines(String text) {
    var normalized = text
        .replaceAll(
          RegExp(r'<(script|style)[^>]*>.*?</\1>',
              caseSensitive: false, dotAll: true),
          '\n',
        )
        .replaceAll(
          RegExp(r'</(p|div|li|tr|h[1-6]|section|article|blockquote)>',
              caseSensitive: false),
          '\n',
        )
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&amp;', '&');
    return normalized
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((line) => line.isNotEmpty)
        .toList();
  }

  List<_LineOp> _lineOps(List<String> from, List<String> to) {
    // Prefixo/sufixo comuns saem do DP: revisão típica mexe no meio.
    var start = 0;
    while (start < from.length &&
        start < to.length &&
        from[start] == to[start]) {
      start++;
    }
    var fromEnd = from.length;
    var toEnd = to.length;
    while (fromEnd > start &&
        toEnd > start &&
        from[fromEnd - 1] == to[toEnd - 1]) {
      fromEnd--;
      toEnd--;
    }
    final ops = <_LineOp>[
      for (var i = 0; i < start; i++)
        _LineOp('unchanged', from[i], fromLine: i + 1, toLine: i + 1),
    ];
    final a = from.sublist(start, fromEnd);
    final b = to.sublist(start, toEnd);
    // LCS clássico sobre o miolo (teto de linhas aplicado antes).
    final dp = List.generate(
      a.length + 1,
      (_) => List<int>.filled(b.length + 1, 0),
    );
    for (var i = a.length - 1; i >= 0; i--) {
      for (var j = b.length - 1; j >= 0; j--) {
        dp[i][j] = a[i] == b[j]
            ? dp[i + 1][j + 1] + 1
            : (dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1]);
      }
    }
    var i = 0;
    var j = 0;
    while (i < a.length && j < b.length) {
      if (a[i] == b[j]) {
        ops.add(_LineOp('unchanged', a[i],
            fromLine: start + i + 1, toLine: start + j + 1));
        i++;
        j++;
      } else if (dp[i + 1][j] >= dp[i][j + 1]) {
        ops.add(_LineOp('removed', a[i], fromLine: start + i + 1));
        i++;
      } else {
        ops.add(_LineOp('added', b[j], toLine: start + j + 1));
        j++;
      }
    }
    while (i < a.length) {
      ops.add(_LineOp('removed', a[i], fromLine: start + i + 1));
      i++;
    }
    while (j < b.length) {
      ops.add(_LineOp('added', b[j], toLine: start + j + 1));
      j++;
    }
    for (var k = 0; k < from.length - fromEnd; k++) {
      ops.add(_LineOp('unchanged', from[fromEnd + k],
          fromLine: fromEnd + k + 1, toLine: toEnd + k + 1));
    }
    return ops;
  }
}

class _LineOp {
  const _LineOp(this.type, this.text, {this.fromLine, this.toLine});

  final String type;
  final String text;
  final int? fromLine;
  final int? toLine;
}
