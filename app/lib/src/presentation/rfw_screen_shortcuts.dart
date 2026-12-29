part of 'rfw_screen_page.dart';

// Atalhos de teclado, foco, formulário editado e ajuda.
// Etapa 12: métodos extraídos de _RfwScreenPageState sem mudar
// comportamento (extension na mesma biblioteca via part; campos,
// initState/dispose e build continuam na classe).

extension _RfwScreenShortcuts on _RfwScreenPageState {
  bool _hardwareKeyHandler(KeyEvent event) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return false;
    return _handleKeyEvent(_focusNode, event) == KeyEventResult.handled;
  }

  void _onContentFocusChanged() {
    // Borda só com o contêiner como foco primário (skip link):
    // hasFocus também é true com descendente focado e desenhava
    // a borda na tela inteira durante o Tab no conteúdo.
    final primary = _contentFocusNode.hasPrimaryFocus;
    if (mounted && primary != _contentFocused) {
      _setState(() => _contentFocused = primary);
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    // Esc fecha a mensagem exibida (SnackBar), mesmo com os atalhos
    // desligados: é a saída de teclado de uma mensagem persistente,
    // sem precisar tabular até o fim da tela atrás dela. Diálogo
    // aberto não passa por aqui (a rota da página não é a atual),
    // então o Esc continua fechando o diálogo primeiro.
    if (event.logicalKey == LogicalKeyboardKey.escape &&
        _MessageBar.isVisible) {
      _MessageBar.dismiss(fallbackFocus: _contentFocusNode);
      return KeyEventResult.handled;
    }
    // Atalhos desligados nas preferências (WCAG 2.1.4): nenhuma tecla
    // é interceptada; recarregar/ajuda continuam nos botões da AppBar
    // e voltar continua no botão "Voltar" do conteúdo da tela.
    if (!_preferences.keyboardShortcutsEnabled) {
      return KeyEventResult.ignored;
    }
    final alt = HardwareKeyboard.instance.isAltPressed;
    if (event.logicalKey == LogicalKeyboardKey.f5) {
      // F5 não descarta formulário editado em silêncio: com foco
      // num campo de texto o atalho é ignorado (anunciado); fora
      // dele, formulário editado pede confirmação antes.
      unawaited(_requestRefresh(fromShortcut: true));
      return KeyEventResult.handled;
    }
    // Alt+1: ir direto ao conteúdo principal (equivale ao skip link).
    if (alt && event.logicalKey == LogicalKeyboardKey.digit1) {
      _focusMainContent();
      return KeyEventResult.handled;
    }
    // Alt+M: ir direto aos botões da mensagem exibida (Manter/Fechar).
    // Sem isto eles só existiam no FIM da ordem de Tab — atrás de uma
    // lista de até 200 itens, inalcançáveis antes de a mensagem
    // expirar. Fechar devolve o foco a onde a pessoa estava.
    if (alt && event.logicalKey == LogicalKeyboardKey.keyM) {
      return _MessageBar.focusControls(fallbackFocus: _contentFocusNode)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    // Alt+H / F1: ajuda de atalhos de teclado.
    if ((alt && event.logicalKey == LogicalKeyboardKey.keyH) ||
        event.logicalKey == LogicalKeyboardKey.f1) {
      _showKeyboardHelp();
      return KeyEventResult.handled;
    }
    // Alt+Seta esquerda: voltar, com a mesma proteção do F5 —
    // ignorado (anunciado) com foco em campo de texto e, com
    // formulário editado, só volta depois de confirmar o descarte.
    if (alt && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      unawaited(_requestBackFromShortcut());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// O foco está num campo de texto editável? Atalho de
  /// recarregar/voltar aí dentro é ignorado: é onde a pessoa está
  /// digitando, e Alt+Seta também é navegação de texto.
  bool get _focusInEditableText {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    var editable = false;
    context.visitAncestorElements((element) {
      if (element.widget is EditableText) editable = true;
      return !editable;
    });
    return editable;
  }

  /// Formulário editado desde que a tela carregou (ou desde o
  /// último envio salvo): recarregar/voltar descartaria isso.
  bool get _formIsDirty {
    final keys = <String>{..._initialFormValues.keys, ..._formValues.keys};
    for (final key in keys) {
      if (!_formValuesEqual(_initialFormValues[key], _formValues[key])) {
        return true;
      }
    }
    return false;
  }

  bool _formValuesEqual(Object? a, Object? b) {
    String normalize(Object? value) {
      if (value == null) return '';
      if (value is List) return value.map(normalize).join(',');
      final text = value.toString().trim();
      // Data inicial em ISO e a mesma data escolhida no calendário
      // (dia/mês/ano) são o mesmo valor, não uma edição.
      final date = _parseFormDate(text);
      if (date != null) return date.toIso8601String();
      return text;
    }

    return normalize(a) == normalize(b);
  }

  DateTime? _parseFormDate(String text) {
    final br = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text);
    final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(text);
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
    return date.year == year && date.month == month && date.day == day
        ? date
        : null;
  }

  /// Confirmação de descarte: Cancelar focado (Enter acidental não
  /// descarta) e, ao cancelar, o foco volta para onde estava.
  Future<bool> _confirmDiscardEditedForm(String action) async {
    final previousFocus = FocusManager.instance.primaryFocus;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Semantics(
          header: true,
          headingLevel: 2,
          child: const Text('Descartar alterações?'),
        ),
        content: Text(
          'Você editou este formulário e ainda não salvou. '
          'Se $action agora, as alterações não salvas serão '
          'descartadas.',
        ),
        actions: <Widget>[
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Continuar editando'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('Descartar e $action'),
          ),
        ],
      ),
    );
    if (confirmed != true && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && previousFocus?.context != null) {
          previousFocus!.requestFocus();
        }
      });
    }
    return confirmed ?? false;
  }

  /// Recarregar pedido pela pessoa (F5, botão da barra, evento
  /// refresh da tela): nunca descarta formulário editado sem
  /// confirmar; pelo atalho, com foco em campo de texto, é
  /// ignorado e anunciado em vez de destruir o que foi digitado.
  Future<void> _requestRefresh({bool fromShortcut = false}) async {
    if (_loadInProgress) {
      _announce('A tela já está carregando. Aguarde.');
      return;
    }
    // Formulário limpo recarrega direto, mesmo com foco em campo:
    // não há edição para perder. Só o editado é ignorado aqui
    // (fora do campo, ele pede confirmação abaixo).
    if (fromShortcut && _focusInEditableText && _formIsDirty) {
      _announce(
        'Recarregar ignorado para não perder o que você está '
        'digitando neste campo. Saia do campo e use F5 de novo '
        'para recarregar.',
      );
      return;
    }
    if (_formIsDirty && !await _confirmDiscardEditedForm('recarregar a tela')) {
      return;
    }
    if (mounted) await _loadScreen(isRefresh: true);
  }

  /// Alt+Seta esquerda: mesma proteção do F5 para voltar.
  /// Formulário limpo volta direto, mesmo com foco em campo.
  Future<void> _requestBackFromShortcut() async {
    if (!Navigator.of(context).canPop() && !_isRootLogin) return;
    if (_focusInEditableText && _formIsDirty) {
      _announce(
        'Voltar ignorado enquanto você está num campo de texto, '
        'para não perder o que digitou. Saia do campo e use '
        'Alt+Seta para a esquerda de novo para voltar.',
      );
      return;
    }
    await _requestBack();
  }

  /// Voltar por qualquer caminho (botão Voltar da tela, botão do
  /// cliente, Alt+Seta, voltar do sistema): passa pelo PopScope
  /// da página, que confirma o descarte se o formulário foi
  /// editado e volta direto se está limpo.
  Future<void> _requestBack() async {
    if (!mounted) return;
    if (_isRootLogin) {
      await _replaceLoginWithHome();
      return;
    }
    if (!Navigator.of(context).canPop()) return;
    await Navigator.of(context).maybePop();
  }

  /// Login sem nada embaixo: é como ele fica depois de "Sair da conta",
  /// que descarta a pilha inteira.
  bool get _isRootLogin =>
      widget.screenId == 'login' && !Navigator.of(context).canPop();

  /// Voltar no login (botão, Alt+Seta, botão ou gesto do sistema) leva à
  /// tela inicial mesmo quando ela não está na pilha. Sem isto, depois de
  /// sair da conta, o botão não fazia nada e o voltar do Android fechava
  /// o app.
  Future<void> _replaceLoginWithHome() async {
    // Já saindo (toque repetido) ou com diálogo aberto: não repete.
    if (_discardConfirmOpen || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (_formIsDirty) {
      _discardConfirmOpen = true;
      final confirmed = await _confirmDiscardEditedForm(
        'voltar à tela inicial',
      );
      _discardConfirmOpen = false;
      if (!confirmed) return;
    }
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => RfwScreenPage(
          screenId: 'home',
          repository: widget.repository,
          apiService: widget.apiService,
          preferences: _preferences,
          onPreferencesChanged: _applyPreferences,
        ),
      ),
    );
  }

  /// PopScope: formulário editado não sai em silêncio por
  /// NENHUM caminho de voltar (inclusive o voltar do sistema,
  /// que não passa pelos botões nem pelos atalhos).
  Future<void> _onPopInvoked(bool didPop) async {
    if (didPop || _allowPop || _discardConfirmOpen) return;
    if (_isRootLogin) {
      await _replaceLoginWithHome();
      return;
    }
    if (!_formIsDirty) {
      _setState(() => _allowPop = true);
      // O PopScope precisa reconstruir (canPop true) antes do
      // maybePop, senão a rota ainda se diz impedida de sair.
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) await Navigator.of(context).maybePop();
      return;
    }
    _discardConfirmOpen = true;
    final confirmed = await _confirmDiscardEditedForm('voltar à tela anterior');
    _discardConfirmOpen = false;
    if (!confirmed || !mounted) return;
    _setState(() => _allowPop = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) await Navigator.of(context).maybePop();
  }

  /// Skip link / Alt+1: foca o contêiner do conteúdo principal (fora
  /// da ordem de Tab; o próximo Tab vai ao primeiro interativo) E
  /// anuncia o título da tela. O contêiner em si não tem semântica,
  /// então sem o anúncio o destino era silencioso para o leitor.
  /// [announceTitle] é falso quando outra mensagem já vai ser lida
  /// (ex.: retorno de um envio), para não anunciar duas coisas.
  void _focusMainContent({bool announceTitle = true}) {
    _contentFocusNode.requestFocus();
    if (!announceTitle) return;
    final title = _result?.screen.title.trim() ?? '';
    _announce(
      title.isEmpty
          ? 'Conteúdo principal${_listCountSuffix()}'
          : 'Conteúdo principal: $title${_listCountSuffix()}',
    );
  }

  /// Contagem da lista principal da tela, quando o contrato SDUI a
  /// expõe (`data.items`): " 42 itens na lista." para a pessoa saber
  /// o tamanho da lista antes de percorrê-la item a item. Só no
  /// estado de conteúdo (ready/sem estado): em loading/error/empty a
  /// tela já anuncia o próprio estado, e items pode vir de reserva.
  String _listCountSuffix() {
    final data = _result?.screen.initialData;
    if (data == null) return '';
    final state = data['state'];
    if (state != null && state != 'ready') return '';
    final items = data['items'];
    if (items is! List || items.isEmpty) return '';
    return items.length == 1
        ? ' 1 item na lista.'
        : ' ${items.length} itens na lista.';
  }

  void _showKeyboardHelp() {
    final shortcutsOn = _preferences.keyboardShortcutsEnabled;
    final text = shortcutsOn
        ? 'Tab e Shift+Tab: navegar entre elementos interativos.\n'
              'Enter ou Espaço: ativar botão ou item selecionado.\n'
              'Alt+1: ir direto ao conteúdo principal.\n'
              'Alt+M: ir aos botões da mensagem exibida '
              '(Manter mensagem / Fechar mensagem).\n'
              'Esc: fechar a mensagem exibida.\n'
              'Alt+Seta para a esquerda: voltar à tela anterior.\n'
              'F5: recarregar a tela.\n'
              'Com formulário editado e não salvo, F5 e Alt+Seta '
              'pedem confirmação antes de descartar; com o foco '
              'num campo de texto, eles são ignorados.\n'
              'Alt+H ou F1: mostrar esta ajuda.\n'
              'Alt+R: mostrar ou esconder a régua de leitura (quando '
              'ativada nas preferências).\n'
              'Alt+Seta para cima/baixo: mover a régua de leitura '
              '(com Shift, passo maior).\n'
              'Alt+Home / Alt+End: régua para o topo ou fim da tela.\n'
              '\n'
              'Você pode desligar estes atalhos em Preferências de '
              'acessibilidade, no botão acima do conteúdo de qualquer '
              'tela.\n'
              '\n'
              'Precisa de ajuda?\n'
              'Depois de entrar na sua conta, use Solicitações de '
              'Acessibilidade no menu principal para pedir ajuda com um '
              'material. Se não conseguir entrar na conta, procure a '
              'equipe de acessibilidade da sua instituição.'
        : 'Os atalhos de teclado (F5, F1 e combinações com Alt) estão '
              'desligados nas suas preferências. Tab e Shift+Tab '
              'continuam navegando entre elementos interativos, e '
              'Enter ou Espaço ativa o elemento selecionado. '
              'Esc continua fechando a mensagem exibida, e os botões '
              'Manter mensagem e Fechar mensagem continuam na ordem '
              'de Tab e na navegação do leitor de tela. '
              'Recarregar e esta ajuda continuam nos botões da barra '
              'superior. Para religar os atalhos, use Preferências de '
              'acessibilidade, no botão acima do conteúdo de qualquer '
              'tela.\n'
              '\n'
              'Precisa de ajuda?\n'
              'Depois de entrar na sua conta, use Solicitações de '
              'Acessibilidade no menu principal para pedir ajuda com um '
              'material. Se não conseguir entrar na conta, procure a '
              'equipe de acessibilidade da sua instituição.';
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Semantics(
          header: true,
          headingLevel: 2,
          child: const Text('Atalhos de teclado'),
        ),
        content: SingleChildScrollView(child: Text(text)),
        actions: <Widget>[
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }
}
