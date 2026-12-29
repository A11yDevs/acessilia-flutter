part of 'acessilia_local_widgets.dart';

// Biblioteca de widgets de acessibilidade (AccessibleLongText etc.).
// Etapa 12: extraído de acessilia_local_widgets.dart sem mudar
// comportamento (mesma biblioteca via part).

/// Biblioteca de widgets de acessibilidade (cabeçalhos, cards, textos).
LocalWidgetLibrary createAcessiliaAccessibilityWidgets() {
  return LocalWidgetLibrary(<String, LocalWidgetBuilder>{
    // Contêiner semântico genérico. Só adiciona semântica quando há algo a
    // dizer (rótulo/dica/cabeçalho/botão/região viva); caso contrário devolve
    // o filho puro, sem nó duplicado e sem parada de Tab.
    'AccessibleSemantics': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']);
      final hint = source.v<String>(<Object>['hint']);
      final isHeader = source.v<bool>(<Object>['isHeader']) ?? false;
      final level = (source.v<int>(<Object>['level']) ?? 2).clamp(1, 6);
      final isButton = source.v<bool>(<Object>['isButton']) ?? false;
      final liveRegion = source.v<bool>(<Object>['liveRegion']) ?? false;
      final child = source.child(<Object>['child']);

      if (label == null &&
          hint == null &&
          !isHeader &&
          !isButton &&
          !liveRegion) {
        return child;
      }
      // Com rótulo próprio, o filho sai da semântica para não duplicar a
      // leitura; sem rótulo, os filhos continuam legíveis normalmente.
      // Cabeçalho sem rótulo ganha contêiner próprio e funde o texto
      // do filho nele: sem contêiner, o cabeçalho fundia no nó do
      // card ancestral e anunciava o card inteiro como título.
      final mergeChildIntoHeader = label == null && isHeader;
      return Semantics(
        label: label,
        hint: hint,
        header: isHeader,
        headingLevel: isHeader ? level : null,
        button: isButton,
        liveRegion: liveRegion,
        container: label != null || mergeChildIntoHeader,
        explicitChildNodes: label == null && !mergeChildIntoHeader,
        child: label != null ? ExcludeSemantics(child: child) : child,
      );
    },
    // Cabeçalho de seção. `level` (1–6) define o nível real do título para o
    // leitor de tela (h1–h6 na web); quando a tela não informa, o padrão é 2
    // (o título da página fica na AppBar). Não é focável por Tab.
    'SemanticHeader': (BuildContext context, DataSource source) {
      final text = source.v<String>(<Object>['text']) ?? '';
      final level = (source.v<int>(<Object>['level']) ?? 2).clamp(1, 6);
      final style = _headingStyle(context, level);
      // O Text fornece o rótulo, fundido neste contêiner: sem
      // `container: true`, um cabeçalho dentro de um card fundia no
      // nó do card e o leitor anunciava o card inteiro (título,
      // status, comentário) como se fosse o título.
      return Semantics(
        container: true,
        header: true,
        headingLevel: level,
        child: Text(text, style: style),
      );
    },
    // Card de conteúdo. Sem onTap é só um contêiner visual: filhos legíveis,
    // nenhuma parada de Tab, nenhum `button: true`. Com onTap, o card inteiro
    // é UM botão (focável, Enter/Espaço, contorno de foco visível) anunciado
    // uma vez pelo rótulo — use apenas quando não houver botões dentro.
    'AccessibleCard': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']);
      final hint = source.v<String>(<Object>['hint']);
      final onTap = source.voidHandler(<Object>['onTap']);
      final elevation = _rfwNumber(source, <Object>['elevation']) ?? 2;
      // margin/padding são compostos (número, lista ou mapa): ler pelo
      // caminho de chaves, nunca v<Object> (asserção do RFW).
      final margin = _edgeInsetsFromSource(source, 'margin');
      final padding =
          _edgeInsetsFromSource(source, 'padding') ?? const EdgeInsets.all(16);
      final content = Padding(
        padding: padding,
        child: source.child(<Object>['child']),
      );

      if (onTap == null) {
        final card = Card(
          elevation: elevation,
          margin: margin,
          clipBehavior: Clip.antiAlias,
          child: content,
        );
        if (label == null && hint == null) return card;
        // Rótulo de grupo sem esconder os filhos (sem duplicar leitura).
        return Semantics(
          label: label,
          hint: hint,
          explicitChildNodes: true,
          child: card,
        );
      }

      if (label != null) {
        // Com rótulo explícito, os textos internos são excluídos
        // para não serem lidos de novo fora do botão — e o foco de
        // teclado do InkWell interno é religado no nó nomeado
        // (AcessiliaFocusLinkedControl): sem religar, o Tab pousava
        // no InkWell excluído e o leitor ficava silencioso, como no
        // switch. O contorno de foco continua por fora do card.
        return AcessiliaFocusLinkedControl(
          label: label,
          hint: hint,
          headingLevel: null,
          enabled: true,
          liveRegion: false,
          selected: null,
          onTap: onTap,
          buildControl: (focusNode) => VisibleFocusOutline(
            child: Card(
              elevation: elevation,
              margin: margin,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                focusNode: focusNode,
                onTap: onTap,
                child: content,
              ),
            ),
          ),
        );
      }
      // Sem rótulo, o nome vem do texto interno: `container: true`
      // (o mesmo padrão do ButtonStyleButton) funde nome, papel de
      // botão, foco e ação de toque num nó só — o foco do InkWell
      // funde aqui e o nó ganha isFocused no Tab (teste etapa F).
      // MergeSemantics aqui duplicava: o nó focável do InkWell não
      // funde e sobrava um segundo nó com o mesmo nome, sem papel
      // de botão.
      return VisibleFocusOutline(
        child: Card(
          elevation: elevation,
          margin: margin,
          clipBehavior: Clip.antiAlias,
          child: Semantics(
            container: true,
            button: true,
            hint: hint,
            child: InkWell(onTap: onTap, child: content),
          ),
        ),
      );
    },
    // Item de lista. O próprio ListTile já é focável/acionável quando tem
    // onTap e já anuncia título+subtítulo+trailing fundidos num nó só:
    // não envolver em Semantics com o mesmo texto. Rótulo/dica explícitos
    // só substituem quando informados (com rótulo, o texto interno —
    // trailing incluso — sai da árvore: quem manda rótulo inclui nele o
    // status/data).
    //
    // `headingLevel` (listas longas, até 200 itens: materiais, fila de
    // revisão, notificações, jobs): o título do item vira cabeçalho
    // navegável daquele nível (a tela manda 3, abaixo do H2 da seção),
    // para o leitor de tela pular de item em item pela navegação por
    // cabeçalhos em vez de ler a lista inteira em sequência. Num item
    // estático o título é um nó de cabeçalho próprio e subtítulo/
    // trailing são nós de texto seguintes (sem fundir tudo no
    // cabeçalho e sem repetir o título). Num item acionável o nó
    // fundido do ListTile acumula cabeçalho+botão: separar o título
    // esconderia a ação ou duplicaria a leitura.
    'AccessibleListTile': (BuildContext context, DataSource source) {
      final title = source.v<String>(<Object>['title']) ?? '';
      final subtitle = source.v<String>(<Object>['subtitle']);
      final trailing = source.optionalChild(<Object>['trailing']);
      final leading = source.optionalChild(<Object>['leading']);
      final onTap = source.voidHandler(<Object>['onTap']);
      final enabled = source.v<bool>(<Object>['enabled']) ?? true;
      final label = source.v<String>(<Object>['label']);
      final hint = source.v<String>(<Object>['hint']);
      final selected = source.v<bool>(<Object>['selected']) ?? false;
      final headingLevel = (source.v<int>(<Object>['headingLevel']) ?? 0).clamp(
        0,
        6,
      );
      final scheme = Theme.of(context).colorScheme;

      if (headingLevel > 0 && onTap == null) {
        // Item estático com título-cabeçalho: layout próprio porque o
        // ListTile funde título+subtítulo+trailing num nó só (o
        // cabeçalho anunciaria o item inteiro). Visual equivalente:
        // título em destaque, subtítulo e trailing abaixo, leading
        // decorativo fora da semântica, alvo/altura mínima de 48px.
        final content = ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Container(
            decoration: selected
                ? BoxDecoration(
                    color: scheme.primaryContainer,
                    border: Border.all(color: scheme.primary, width: 2),
                    borderRadius: BorderRadius.circular(8),
                  )
                : null,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            // Selecionado: fundo primaryContainer pede texto/ícone em
            // onPrimaryContainer. Sem isto o corpo herdava onSurface
            // sobre esse fundo — em alto contraste escuro, branco
            // sobre o contêiner claro (ilegível, guideline reprovava).
            child: DefaultTextStyle.merge(
              style: TextStyle(
                color: selected ? scheme.onPrimaryContainer : null,
              ),
              child: IconTheme.merge(
                data: IconThemeData(
                  color: selected ? scheme.onPrimaryContainer : null,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (leading != null) ...<Widget>[
                      ExcludeSemantics(child: leading),
                      const SizedBox(width: 16),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          // Contêineres próprios em cada texto: o card
                          // ancestral funde a semântica dos filhos num nó
                          // só, e sem contêiner o cabeçalho anunciaria
                          // título+subtítulo+trailing juntos.
                          Semantics(
                            container: true,
                            header: true,
                            headingLevel: headingLevel,
                            child: Text(
                              title,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    // titleMedium traz onSurface explícito:
                                    // o merge acima não o sobrescreve.
                                    color: selected
                                        ? scheme.onPrimaryContainer
                                        : null,
                                  ),
                            ),
                          ),
                          if (subtitle != null &&
                              subtitle.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 4),
                            Semantics(container: true, child: Text(subtitle)),
                          ],
                          if (trailing != null) ...<Widget>[
                            const SizedBox(height: 4),
                            Semantics(container: true, child: trailing),
                          ],
                          if (selected) ...<Widget>[
                            const SizedBox(height: 4),
                            // Selecionado não é só cor/fundo: texto também.
                            Semantics(
                              container: true,
                              child: const Text('Selecionado'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        if (label == null && hint == null) return content;
        return Semantics(
          container: label != null,
          label: label,
          hint: hint,
          // Com rótulo próprio ele É o cabeçalho (o conteúdo interno
          // sai da árvore, como no tile comum); sem rótulo, só a dica
          // acompanha e os filhos continuam legíveis.
          header: label != null,
          headingLevel: label != null ? headingLevel : null,
          explicitChildNodes: label == null,
          child: label != null ? ExcludeSemantics(child: content) : content,
        );
      }

      // O foco de teclado é parâmetro porque, no item rotulado, quem
      // o recebe é o wrapper semântico nomeado (_FocusLinkedControl):
      // o ListTile interno fica fora da semântica e, sem religar, o
      // Tab pousava nele em silêncio para o leitor de tela.
      Widget buildTile(FocusNode? focusNode) {
        // Reflow (320px com texto a 200%): o trailing de status ao
        // lado do título consumia o tile inteiro ("Trailing widget
        // consumes the entire tile width") e espremia o título.
        // Em largura estreita com texto ampliado o status desce para
        // baixo do subtítulo — mesmo empilhamento da variante
        // heading — e o título fica com a largura toda. A semântica
        // não muda: continua fundido no nó único do item, na ordem
        // título, subtítulo, status.
        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final stackTrailing =
                trailing != null &&
                constraints.maxWidth.isFinite &&
                constraints.maxWidth < 480 &&
                textScale >= 1.3;
            Widget tile = ListTile(
              focusNode: focusNode,
              title: Text(title),
              subtitle: stackTrailing
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (subtitle != null && subtitle.isNotEmpty) ...[
                          Text(subtitle),
                          const SizedBox(height: 4),
                        ],
                        trailing,
                      ],
                    )
                  : subtitle != null
                  ? Text(subtitle)
                  : null,
              // Leading é ícone decorativo nas telas do servidor (ex.:
              // notificações): excluído para não entrar na árvore sem nome.
              // Trailing NÃO é excluído: o servidor põe ali status/data
              // reais (matrícula, solicitação, processamento, data da
              // notificação) e o ListTile funde título+subtítulo+trailing
              // num nó só — excluir fazia esse texto nunca ser falado.
              // Ícone decorativo no trailing continua fora: Icon sem
              // semanticLabel não cria nó; ícone rotulado funde o rótulo,
              // que é o comportamento certo. Interativo no trailing não é
              // suportado: fundiria no nó do item.
              leading: leading == null
                  ? null
                  : ExcludeSemantics(child: leading),
              trailing: stackTrailing ? null : trailing,
              onTap: enabled ? onTap : null,
              enabled: enabled,
              selected: selected,
              // Estado selecionado não é só cor: o ListTile anuncia
              // "selected" via semântica e ganha fundo + contorno. O
              // texto/ícone sobre primaryContainer é
              // onPrimaryContainer — o padrão do ListTile é primary,
              // que reprova a guideline de contraste nesse fundo,
              // sobretudo em alto contraste.
              selectedColor: scheme.onPrimaryContainer,
              selectedTileColor: scheme.primaryContainer,
              focusColor: scheme.primary.withValues(alpha: 0.18),
              hoverColor: scheme.primary.withValues(alpha: 0.08),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: selected
                    ? BorderSide(color: scheme.primary, width: 2)
                    : BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              minLeadingWidth: 24,
              minVerticalPadding: 12,
            );
            tile = ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: tile,
            );
            if (onTap != null) {
              tile = VisibleFocusOutline(
                borderRadius: BorderRadius.circular(8),
                child: tile,
              );
            }
            return tile;
          },
        );
      }

      if (label != null && onTap != null) {
        // Item acionável com rótulo próprio (com ou sem
        // headingLevel): UM nó nomeado (botão, e cabeçalho quando
        // headingLevel > 0) com o foco de teclado do ListTile
        // interno religado nele — ver _FocusLinkedControl. Antes o
        // Semantics rotulado excluía o tile e o Tab pousava no tile
        // sem o nó nomeado ganhar isFocused: silêncio no leitor.
        return AcessiliaFocusLinkedControl(
          label: label,
          hint: hint,
          headingLevel: headingLevel > 0 ? headingLevel : null,
          enabled: enabled,
          liveRegion: false,
          selected: selected,
          onTap: enabled ? onTap : null,
          buildControl: buildTile,
        );
      }
      final tile = buildTile(null);
      if (label == null && hint == null) {
        // Item acionável com headingLevel: o Semantics de cabeçalho
        // funde no nó único do ListTile (título+subtítulo+trailing,
        // botão e cabeçalho num nó só, sem leitura duplicada).
        if (headingLevel == 0) return tile;
        return Semantics(header: true, headingLevel: headingLevel, child: tile);
      }
      return Semantics(
        label: label,
        hint: hint,
        header: headingLevel > 0 && label != null,
        headingLevel: headingLevel > 0 && label != null ? headingLevel : null,
        explicitChildNodes: label == null,
        child: label != null
            ? ExcludeSemantics(child: tile)
            : headingLevel > 0
            ? Semantics(header: true, headingLevel: headingLevel, child: tile)
            : tile,
      );
    },
    // Texto estático: legível pela semântica, nunca parada de Tab. Rótulo
    // alternativo (label) substitui o texto na leitura sem duplicar.
    'AccessibleText': (BuildContext context, DataSource source) {
      final text = source.v<String>(<Object>['text']) ?? '';
      final label = source.v<String>(<Object>['label']);
      final hint = source.v<String>(<Object>['hint']);
      final isLiveRegion = source.v<bool>(<Object>['liveRegion']) ?? false;

      // `style` é um mapa: ler campo a campo pelo caminho de chaves.
      // v<Map> dispara a asserção do RFW e derruba a tela.
      TextStyle? textStyle;
      if (source.isMap(<Object>['style'])) {
        textStyle = TextStyle(
          fontSize: _rfwNumber(source, <Object>['style', 'fontSize']),
          fontWeight: switch (source.v<String>(<Object>[
            'style',
            'fontWeight',
          ])) {
            'w100' => FontWeight.w100,
            'w200' => FontWeight.w200,
            'w300' => FontWeight.w300,
            'w400' || 'normal' => FontWeight.normal,
            'w500' => FontWeight.w500,
            'w600' => FontWeight.w600,
            'w700' || 'bold' => FontWeight.bold,
            'w800' => FontWeight.w800,
            'w900' => FontWeight.w900,
            _ => null,
          },
          color: _rfwStyleColor(source),
        );
      }

      final textWidget = Text(text, style: textStyle);
      if (label == null && hint == null && !isLiveRegion) return textWidget;
      return Semantics(
        label: label,
        hint: hint,
        liveRegion: isLiveRegion,
        child: label != null ? ExcludeSemantics(child: textWidget) : textWidget,
      );
    },
    // Texto longo de leitura (conteúdo do material): UM nó de
    // semântica por parágrafo/cabeçalho/item, nunca o material
    // inteiro num Text gigante que o leitor só ouve todo ou pula
    // todo. `blocks` é a lista estruturada do servidor
    // ({kind, text, level, ordered, listIndex, listDepth}, do HTML
    // processado); sem ela (cache/tela antiga) o `text` corrido é
    // quebrado aqui em parágrafos com cabeçalhos detectados. Um
    // primeiro bloco igual ao `title` é descartado: o título já é o
    // cabeçalho da tela e não pode ser lido duas vezes.
    //
    // Selecionável via SelectionArea (arrastar/toque longo copia,
    // inclusive atravessando parágrafos) com UMA parada de Tab para
    // a região inteira — SelectableText por parágrafo viraria campo
    // de texto na semântica e uma parada de Tab por parágrafo. Cada
    // bloco tem Semantics(container: true): sem isso a SelectionArea
    // funde os parágrafos vizinhos num nó só de novo.
    'AccessibleLongText': (BuildContext context, DataSource source) {
      final title = source.v<String>(<Object>['title']) ?? '';
      var blocks = _longTextBlocksFromSource(source);
      if (blocks.isEmpty) {
        blocks = _longTextBlocksFromPlainText(
          source.v<String>(<Object>['text']) ?? '',
        );
      }
      if (blocks.isNotEmpty &&
          title.trim().isNotEmpty &&
          _normalizedTitleCompare(blocks.first.text) ==
              _normalizedTitleCompare(title)) {
        blocks = blocks.sublist(1);
      }
      // Nenhum nó gigante, mesmo com bloco longo de cache antigo:
      // parágrafo/item/citação/pré-formatado são repartidos aqui.
      blocks = _expandLongTextBlocks(blocks);
      if (blocks.isEmpty) return const SizedBox.shrink();

      final theme = Theme.of(context);
      final bodyStyle = theme.textTheme.bodyLarge?.copyWith(height: 1.5);
      final children = <Widget>[];
      for (var i = 0; i < blocks.length; i++) {
        final block = blocks[i];
        final isHeading = block.kind == 'heading';
        final Widget content = switch (block.kind) {
          'heading' => Semantics(
            container: true,
            header: true,
            headingLevel: block.level.clamp(3, 6),
            child: Text(block.text, style: _headingStyle(context, block.level)),
          ),
          'listItem' => Semantics(
            container: true,
            child: Padding(
              padding: EdgeInsets.only(left: 16.0 * (block.listDepth + 1)),
              child: Text(
                // Ordenado sem índice conhecido: sem número, nunca
                // um "0." inventado.
                block.ordered
                    ? (block.listIndex != null
                          ? '${block.listIndex}. ${block.text}'
                          : block.text)
                    : '• ${block.text}',
                style: bodyStyle,
              ),
            ),
          ),
          // Citação: a barra lateral/italico são só visuais, então o
          // papel vai no rótulo ("Citação: ...") com o filho fora da
          // semântica para não ler duas vezes; o texto continua
          // selecionável na SelectionArea.
          'blockquote' => Semantics(
            container: true,
            label: 'Citação: ${block.text}',
            child: ExcludeSemantics(
              child: Container(
                padding: const EdgeInsets.only(left: 12),
                decoration: BoxDecoration(
                  border: Border(
                    left: BorderSide(
                      color: theme.colorScheme.primary,
                      width: 3,
                    ),
                  ),
                ),
                child: Text(
                  block.text,
                  style: bodyStyle?.copyWith(fontStyle: FontStyle.italic),
                ),
              ),
            ),
          ),
          'preformatted' => Semantics(
            container: true,
            child: Text(
              block.text,
              style: bodyStyle?.copyWith(fontFamily: 'monospace'),
            ),
          ),
          _ => Semantics(
            container: true,
            child: Text(block.text, style: bodyStyle),
          ),
        };
        children.add(
          Padding(
            padding: EdgeInsets.only(
              top: isHeading && i > 0 ? 12 : 0,
              bottom: 12,
            ),
            child: content,
          ),
        );
      }
      return SelectionArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      );
    },
    // Ícone com significado: exige rótulo textual. Sem rótulo é decorativo e
    // sai da árvore de semântica (estado nunca só por ícone/cor).
    'AccessibleIcon': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']);
      final iconName = source.v<String>(<Object>['icon']) ?? '';
      final size = _rfwNumber(source, <Object>['size']) ?? 24;
      final icon = Icon(_iconByName(iconName), size: size);
      if (label == null || label.isEmpty) {
        return ExcludeSemantics(child: icon);
      }
      return Semantics(label: label, image: true, child: icon);
    },
    // Indicador de carregamento sempre com rótulo anunciado.
    'AccessibleLoading': (BuildContext context, DataSource source) {
      final label = source.v<String>(<Object>['label']) ?? 'Carregando…';
      return Semantics(
        liveRegion: true,
        label: label,
        child: ExcludeSemantics(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const CircularProgressIndicator(semanticsLabel: 'Carregando'),
              const SizedBox(height: 12),
              Text(label),
            ],
          ),
        ),
      );
    },
  });
}

IconData _iconByName(String name) {
  return switch (name) {
    'check' || 'check_circle' => Icons.check_circle,
    'error' || 'warning' => Icons.warning_amber,
    'info' => Icons.info_outline,
    'play' => Icons.play_circle_outline,
    'pause' => Icons.pause_circle_outline,
    'download' => Icons.download_outlined,
    'upload' => Icons.upload_outlined,
    'book' || 'material' => Icons.menu_book_outlined,
    'course' || 'school' => Icons.school_outlined,
    'settings' => Icons.settings_outlined,
    'person' || 'user' => Icons.person_outline,
    'lock' => Icons.lock_outline,
    'refresh' => Icons.refresh,
    'arrow_forward' || 'next' => Icons.arrow_forward,
    'arrow_back' || 'back' => Icons.arrow_back,
    _ => Icons.circle_outlined,
  };
}
