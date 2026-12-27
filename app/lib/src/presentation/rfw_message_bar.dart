part of 'rfw_screen_page.dart';

// Barra de mensagem acessível (SnackBar operável por teclado/leitor).
// Etapa 12: extraída de rfw_screen_page.dart sem mudar comportamento
// (mesma biblioteca via part).

/// Mensagem exibida (SnackBar) com tempo realmente operável por
/// teclado e leitor de tela.
///
/// O SnackBar cru punha a ação "Manter" no fim da ordem de Tab —
/// atrás do conteúdo inteiro (listas de até 200 itens) — e expirava
/// em 6–10s: inalcançável para quem navega por Tab/leitor. Aqui:
///
/// * mensagem importante é persistente até fechar (botão "Fechar
///   mensagem" ou Esc);
/// * mensagem comum dura [timedDuration] e o botão "Manter mensagem"
///   cancela o prazo SEM reexibir o SnackBar — reexibir reanunciaria
///   o texto pela região viva (leitura duplicada);
/// * Alt+M move o foco direto aos botões da mensagem, de qualquer
///   ponto da tela, e fechar devolve o foco a onde a pessoa estava;
/// * o texto é anunciado uma vez só, pela região viva do conteúdo.
///
/// O estado é estático porque a mensagem vive no ScaffoldMessenger
/// do app e sobrevive à troca de tela (ex.: "Autenticação
/// bem-sucedida" continua no painel): Esc/Alt+M precisam funcionar
/// na tela nova, cujo State não foi quem mostrou a mensagem. Só há
/// uma mensagem por vez; mostrar outra substitui a anterior.
///
/// Navegação: ao trocar de Scaffold o ScaffoldMessenger MOVE o
/// SnackBar — o conteúdo antigo é descartado e um novo nasce no
/// Scaffold da tela nova. O descarte NÃO pode zerar o estado (era o
/// bug: Fechar/Esc/Alt+M/expiração mortos na tela nova e mensagem
/// persistente presa para sempre). Por isso o conteúdo se
/// re-registra ao nascer ([_contentMounted]): messenger, prazo
/// restante, "mantida" e fallback da tela atual voltam a valer. O
/// token da instância montada impede que o descarte do conteúdo
/// ANTIGO (que pode acontecer depois de o novo já ter nascido)
/// apague o registro do novo.
class _MessageBar {
  _MessageBar._();

  /// Prazo da mensagem comum: tempo de ouvir o anúncio, decidir e
  /// alcançar "Manter mensagem" (Alt+M + Enter), sem pressa.
  static const Duration timedDuration = Duration(seconds: 20);

  static int _generation = 0;

  /// Geração dispensada de propósito (Fechar/Esc/expiração): um
  /// conteúdo dessa geração que (re)nasça durante a animação de
  /// saída não ressuscita a mensagem.
  static int _dismissedGeneration = 0;
  static Timer? _timer;
  static ScaffoldMessengerState? _messenger;

  /// Mensagem no ar (mostrada e não dispensada). Falso enquanto o
  /// conteúdo está entre Scaffolds (descartado, ainda não renascido)
  /// e depois do descarte definitivo da árvore.
  static bool _active = false;
  static bool _kept = false;
  static FocusNode? _returnFocus;

  /// Instância do conteúdo atualmente montada (token): só o descarte
  /// DELA limpa o registro; o descarte da instância anterior, movida
  /// para outro Scaffold, é ignorado.
  static Object? _mountedContent;

  /// Prazo absoluto da mensagem comum e, enquanto o conteúdo está
  /// fora da árvore (troca de Scaffold), o tempo que restava: a
  /// troca de tela não reinicia nem consome o prazo da pessoa.
  static DateTime? _expiresAt;
  static Duration? _remainingWhileUnmounted;

  /// Conteúdo da tela ATUAL (registrado a cada build da página que é
  /// a rota atual): destino do foco ao fechar/expirar/substituir
  /// quando não há [_returnFocus] válido nesta tela — ou seja,
  /// quando a pessoa chegou aos botões por Tab, não pelo Alt+M, ou
  /// quando a mensagem atravessou uma navegação. Sem isto o botão
  /// focado saía da árvore e o foco caía no início da ordem de Tab
  /// (skip link), longe de onde a pessoa estava — ou tentava voltar
  /// para uma tela já descartada (login após entrar no painel).
  static FocusNode? _currentPageFallback;
  static FocusNode? _fallbackFocus;

  /// Nós de foco dos botões da mensagem (um de cada, reutilizados:
  /// só existe uma mensagem por vez). Vivem pelo tempo do app, como
  /// o próprio ScaffoldMessenger.
  static final FocusNode keepFocusNode = FocusNode(
    debugLabel: 'manter-mensagem',
  );
  static final FocusNode closeFocusNode = FocusNode(
    debugLabel: 'fechar-mensagem',
  );

  static bool get isVisible => _active;

  /// Página que virou a rota atual: o fallback passa a ser o
  /// conteúdo dela, inclusive para uma mensagem que já estava no ar
  /// vinda da tela anterior.
  static void _registerCurrentPage(FocusNode contentFocus) {
    _currentPageFallback = contentFocus;
    if (_active) _fallbackFocus = contentFocus;
  }

  static void _unregisterPage(FocusNode contentFocus) {
    if (_currentPageFallback == contentFocus) _currentPageFallback = null;
    if (_fallbackFocus == contentFocus) _fallbackFocus = null;
    if (_returnFocus == contentFocus) _returnFocus = null;
  }

  /// Nó utilizável como destino de foco NESTA tela: montado e na
  /// rota atual (um nó da tela anterior, ainda na pilha, não pode
  /// receber o foco por baixo da tela nova).
  static bool _usableFocus(FocusNode? node) {
    final context = node?.context;
    if (node == null || context == null) return false;
    return ModalRoute.of(context)?.isCurrent ?? true;
  }

  static void show(
    BuildContext context,
    String message, {
    required bool persistent,
    required bool shortcutsEnabled,
    required FocusNode fallbackFocus,
  }) {
    final messenger = ScaffoldMessenger.of(context);
    // Substituir com o foco nos botões da mensagem antiga: o botão
    // focado pode nem existir na nova (Manter some numa persistente)
    // e o foco cairia no início da ordem de Tab. Guarda para onde
    // devolver — de onde veio o Alt+M, se houve e ainda vale nesta
    // tela, senão o conteúdo — e devolve depois do frame, já com a
    // mensagem nova na árvore.
    final primary = FocusManager.instance.primaryFocus;
    final focusInMessage =
        _active && (primary == keepFocusNode || primary == closeFocusNode);
    final restoreFocus = focusInMessage
        ? (_usableFocus(_returnFocus) ? _returnFocus : fallbackFocus)
        : null;
    _timer?.cancel();
    _timer = null;
    _generation++;
    final generation = _generation;
    _messenger = messenger;
    _active = true;
    _kept = persistent;
    _returnFocus = null;
    _fallbackFocus = fallbackFocus;
    _remainingWhileUnmounted = null;
    _expiresAt = persistent ? null : DateTime.now().add(timedDuration);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        // Persistente de verdade: quem fecha é a pessoa (botão/Esc)
        // ou o timer próprio abaixo, nunca o prazo interno — com
        // `persist: true` o timer interno do SnackBar dispara e não
        // esconde nada.
        persist: true,
        duration: timedDuration,
        showCloseIcon: false,
        content: _MessageBarContent(
          key: ValueKey<int>(generation),
          message: message,
          persistent: persistent,
          shortcutsEnabled: shortcutsEnabled,
          generation: generation,
        ),
      ),
    );
    if (!persistent) _startTimer(generation, timedDuration);
    if (restoreFocus != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (generation != _generation || !_active) return;
        final target = _usableFocus(restoreFocus)
            ? restoreFocus
            : fallbackFocus;
        if (_usableFocus(target)) target.requestFocus();
      });
    }
  }

  static void _startTimer(int generation, Duration duration) {
    _timer?.cancel();
    _timer = Timer(duration, () {
      if (generation == _generation) dismiss();
    });
  }

  /// O conteúdo (re)nasceu num Scaffold — primeira exibição ou
  /// mudança de tela: re-registra messenger/fallback/prazo para
  /// Fechar, Esc, Alt+M e expiração voltarem a funcionar na tela
  /// nova. Devolve se a mensagem já estava "mantida" (persistente
  /// ou Manter já usado antes da navegação), para o botão Manter
  /// não reaparecer numa mensagem já mantida.
  static bool _contentMounted(
    BuildContext context,
    int generation,
    Object token, {
    required bool persistent,
  }) {
    if (generation != _generation) return persistent;
    _mountedContent = token;
    if (generation == _dismissedGeneration) return _kept;
    _active = true;
    _messenger = ScaffoldMessenger.of(context);
    // Fallback é o conteúdo da tela atual, não o da tela que mostrou
    // a mensagem; retorno de foco de outra tela não vale mais.
    if (_usableFocus(_currentPageFallback)) {
      _fallbackFocus = _currentPageFallback;
    } else if (!_usableFocus(_fallbackFocus)) {
      _fallbackFocus = null;
    }
    if (!_usableFocus(_returnFocus)) _returnFocus = null;
    // Prazo: se o timer morreu no descarte do conteúdo anterior,
    // retoma do tempo que restava (sem reiniciar os 20s).
    if (!_kept && _timer == null) {
      final remaining =
          _remainingWhileUnmounted ??
          _expiresAt?.difference(DateTime.now()) ??
          timedDuration;
      final duration = remaining.isNegative ? Duration.zero : remaining;
      _remainingWhileUnmounted = null;
      _expiresAt = DateTime.now().add(duration);
      _startTimer(generation, duration);
    }
    return _kept;
  }

  /// O conteúdo saiu da árvore. Se outra instância já nasceu no
  /// Scaffold novo, este descarte é o da instância antiga e não toca
  /// em nada. Se é a instância registrada, a mensagem fica suspensa
  /// (timer cancelado guardando o restante, para não vazar nem
  /// disparar sem tela) até renascer em outro Scaffold — ou para
  /// sempre, se a árvore foi descartada de vez.
  static void _contentDisposed(int generation, Object token) {
    if (generation != _generation || token != _mountedContent) return;
    _mountedContent = null;
    _active = false;
    if (_timer != null) {
      _timer!.cancel();
      _timer = null;
      final remaining = _expiresAt?.difference(DateTime.now());
      _remainingWhileUnmounted = remaining == null || remaining.isNegative
          ? Duration.zero
          : remaining;
      _expiresAt = null;
    }
  }

  /// "Manter mensagem": cancela o prazo sem reexibir/reanunciar a
  /// mensagem, avisa que ela ficou e leva o foco ao botão de fechar
  /// (o botão Manter some da tela ao ser usado).
  static void keep() {
    if (!_active) return;
    _timer?.cancel();
    _timer = null;
    _kept = true;
    _expiresAt = null;
    _remainingWhileUnmounted = null;
    final context = _messenger?.context;
    if (context != null &&
        context.mounted &&
        MediaQuery.supportsAnnounceOf(context)) {
      SemanticsService.sendAnnouncement(
        View.of(context),
        'Mensagem mantida na tela. Use o botão Fechar mensagem '
        'para dispensar.',
        Directionality.of(context),
      );
    }
    if (closeFocusNode.context != null) closeFocusNode.requestFocus();
  }

  /// Fecha a mensagem (botão Fechar, Esc ou expiração do prazo). Se
  /// o foco de teclado estava nos botões dela, ele volta para onde a
  /// pessoa estava antes do Alt+M; sem Alt+M válido nesta tela
  /// (chegou por Tab, ou a mensagem atravessou uma navegação), volta
  /// para o conteúdo da tela atual — [fallbackFocus] dela, ou o
  /// registrado — nunca para o início da ordem de Tab nem para uma
  /// tela descartada. Se o foco estava em outro lugar (Esc no meio
  /// da navegação, toque do leitor), ele não é movido.
  static void dismiss({FocusNode? fallbackFocus}) {
    if (!_active) return;
    if (fallbackFocus != null) _fallbackFocus = fallbackFocus;
    _timer?.cancel();
    _timer = null;
    _active = false;
    _dismissedGeneration = _generation;
    _expiresAt = null;
    _remainingWhileUnmounted = null;
    final primary = FocusManager.instance.primaryFocus;
    final focusInMessage =
        primary == keepFocusNode || primary == closeFocusNode;
    final messenger = _messenger;
    if (messenger != null && messenger.mounted) {
      messenger.hideCurrentSnackBar();
    }
    if (focusInMessage) {
      if (_usableFocus(_returnFocus)) {
        _returnFocus!.requestFocus();
      } else if (_usableFocus(_fallbackFocus)) {
        _fallbackFocus!.requestFocus();
      } else if (_usableFocus(_currentPageFallback)) {
        _currentPageFallback!.requestFocus();
      }
    }
    _returnFocus = null;
  }

  /// Alt+M: foco direto no primeiro botão da mensagem (Manter, ou
  /// Fechar se ela já é persistente/mantida), guardando de onde o
  /// foco veio para devolvê-lo ao fechar. [fallbackFocus] atualiza o
  /// conteúdo de destino para a tela atual (a mensagem sobrevive à
  /// troca de tela). Falso se não há mensagem montada.
  static bool focusControls({FocusNode? fallbackFocus}) {
    if (!_active) return false;
    final target = _kept ? closeFocusNode : keepFocusNode;
    if (target.context == null) return false;
    if (fallbackFocus != null) _fallbackFocus = fallbackFocus;
    final primary = FocusManager.instance.primaryFocus;
    if (primary != keepFocusNode && primary != closeFocusNode) {
      _returnFocus = primary;
    }
    target.requestFocus();
    return true;
  }
}

/// Conteúdo da mensagem: texto em região viva (anúncio único), dica
/// visual de teclado e os botões Manter/Fechar com alvo de 48px e
/// foco visível sobre o fundo invertido do SnackBar.
///
/// Mensagem longa tem teto de altura (60% da tela): o texto rola
/// dentro do teto e os botões ficam fixos abaixo da área rolável,
/// sempre visíveis e alcançáveis — sem teto, a 320x640 com fonte a
/// 200% uma mensagem longa cobria a tela inteira e empurrava os
/// botões para fora. Mensagem curta continua curta (o teto é
/// máximo, não altura fixa).
class _MessageBarContent extends StatefulWidget {
  const _MessageBarContent({
    super.key,
    required this.message,
    required this.persistent,
    required this.shortcutsEnabled,
    required this.generation,
  });

  final String message;
  final bool persistent;
  final bool shortcutsEnabled;
  final int generation;

  @override
  State<_MessageBarContent> createState() => _MessageBarContentState();
}

class _MessageBarContentState extends State<_MessageBarContent> {
  bool _kept = false;
  final ScrollController _scrollController = ScrollController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Nascer (ou renascer em outro Scaffold após navegar) re-registra
    // a mensagem; "mantida" vem do estado compartilhado para o
    // botão Manter não reaparecer depois da navegação.
    final kept = _MessageBar._contentMounted(
      context,
      widget.generation,
      this,
      persistent: widget.persistent,
    );
    if (kept != _kept) _kept = kept;
  }

  @override
  void dispose() {
    _MessageBar._contentDisposed(widget.generation, this);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final buttonStyle = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll<Size>(Size(64, 48)),
      padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
        EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      ),
      foregroundColor: WidgetStatePropertyAll<Color>(scheme.inversePrimary),
      side: WidgetStateProperty.resolveWith<BorderSide?>((states) {
        if (states.contains(WidgetState.focused)) {
          return BorderSide(color: scheme.onInverseSurface, width: 3);
        }
        return null;
      }),
      overlayColor: WidgetStateProperty.resolveWith<Color?>((states) {
        if (states.contains(WidgetState.focused)) {
          return scheme.onInverseSurface.withValues(alpha: 0.22);
        }
        return null;
      }),
    );
    final hintText = widget.shortcutsEnabled
        ? 'Alt+M: botões da mensagem. Esc: fechar.'
        : 'Esc: fechar esta mensagem.';
    final hintStyle = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: scheme.onInverseSurface);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // Teto de 60% da tela, mas mensagem curta continua curta: o
        // viewport da rolagem estica até o teto se ele for só um
        // máximo, então a altura natural (texto + dica + botões,
        // medidos com a fonte/escala reais) limita o teto. Se a
        // medição errar por poucos pixels, quem absorve é a área
        // rolável do texto — os botões ficam fixos e visíveis.
        final cap = MediaQuery.sizeOf(context).height * 0.6;
        final natural = _naturalHeight(
          context,
          constraints.maxWidth,
          hintText: hintText,
          hintStyle: hintStyle,
        );
        final maxHeight = natural < cap ? natural : cap;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              // Texto + dica rolam dentro do teto; os botões ficam fora
              // da rolagem, sempre visíveis.
              Flexible(
                fit: FlexFit.loose,
                child: Scrollbar(
                  controller: _scrollController,
                  child: SingleChildScrollView(
                    controller: _scrollController,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Semantics(
                          liveRegion: true,
                          child: Text(widget.message),
                        ),
                        const SizedBox(height: 4),
                        // Dica só visual: quem usa leitor de tela já recebe
                        // o anúncio e encontra os botões pela navegação;
                        // repetir a dica na semântica alongaria toda
                        // mensagem.
                        ExcludeSemantics(
                          child: Text(hintText, style: hintStyle),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Wrap, não Row: a 320px com fonte a 200% "Manter mensagem"
              // + "Fechar mensagem" não cabem lado a lado e a Row
              // transbordava (texto cortado/overflow). Empilhados, cada
              // botão quebra o próprio rótulo se ainda faltar largura.
              // Fora da área rolável: sempre visíveis, mesmo com o texto
              // longo rolado até o fim.
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: <Widget>[
                    if (!_kept)
                      Semantics(
                        hint: 'Mantém esta mensagem na tela até você fechar',
                        child: TextButton(
                          focusNode: _MessageBar.keepFocusNode,
                          style: buttonStyle,
                          onPressed: () {
                            setState(() => _kept = true);
                            _MessageBar.keep();
                          },
                          child: const Text(
                            'Manter mensagem',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    TextButton(
                      focusNode: _MessageBar.closeFocusNode,
                      style: buttonStyle,
                      onPressed: () => _MessageBar.dismiss(),
                      child: const Text(
                        'Fechar mensagem',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Altura natural do conteúdo (mensagem + dica + botões) na
  /// largura disponível, com fonte e escala reais. Serve só para
  /// não esticar mensagem curta até o teto de 60% da tela.
  double _naturalHeight(
    BuildContext context,
    double width, {
    required String hintText,
    required TextStyle? hintStyle,
  }) {
    if (!width.isFinite || width <= 0) return double.infinity;
    final textScaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    Size measure(String text, TextStyle? style, double maxWidth) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: textScaler,
      )..layout(maxWidth: maxWidth);
      final size = painter.size;
      painter.dispose();
      return size;
    }

    final messageHeight = measure(
      widget.message,
      DefaultTextStyle.of(context).style,
      width,
    ).height;
    final hintHeight = measure(hintText, hintStyle, width).height;
    // Botões (Wrap com spacing 8 / runSpacing 4, padding 12, alvo
    // mínimo 64x48): simula as linhas como o Wrap as monta.
    final labelStyle = Theme.of(context).textTheme.labelLarge;
    final labels = <String>[if (!_kept) 'Manter mensagem', 'Fechar mensagem'];
    var buttonsHeight = 0.0;
    var rowWidth = 0.0;
    var rowHeight = 0.0;
    for (final label in labels) {
      final singleLine = measure(label, labelStyle, double.infinity);
      final buttonWidth = (singleLine.width + 24).clamp(64.0, width);
      final textHeight = singleLine.width + 24 <= width
          ? singleLine.height
          : measure(label, labelStyle, width - 24).height;
      final buttonHeight = textHeight + 24 < 48 ? 48.0 : textHeight + 24;
      if (rowWidth > 0 && rowWidth + 8 + buttonWidth > width) {
        buttonsHeight += rowHeight + 4;
        rowWidth = buttonWidth;
        rowHeight = buttonHeight;
      } else {
        rowWidth += (rowWidth > 0 ? 8 : 0) + buttonWidth;
        if (buttonHeight > rowHeight) rowHeight = buttonHeight;
      }
    }
    buttonsHeight += rowHeight;
    // +4 de respiro para arredondamento de linha.
    return messageHeight + 4 + hintHeight + buttonsHeight + 4;
  }
}
