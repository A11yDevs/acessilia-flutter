part of 'rfw_screen_page.dart';

// AppBar, skip link, barras e diálogos de preferências/senha.
// Etapa 12: métodos extraídos de _RfwScreenPageState sem mudar
// comportamento (extension na mesma biblioteca via part; campos,
// initState/dispose e build continuam na classe).

extension _RfwScreenChrome on _RfwScreenPageState {
  /// "Sair da conta" na AppBar sempre que há sessão (menos na própria
  /// tela de login): sair não pode exigir voltar ao dashboard.
  bool get _showLogoutAction => _hasSession && widget.screenId != 'login';

  /// Altura da AppBar para o título INTEIRO, quebrando linha: mede o
  /// título com a fonte/escala reais na largura que sobra (menos botão
  /// voltar e ações) em vez de cortar com ellipsis a 200% de fonte.
  double _appBarHeight(String title) {
    final theme = Theme.of(context);
    final style =
        theme.appBarTheme.titleTextStyle ??
        theme.textTheme.titleLarge ??
        const TextStyle(fontSize: 20);
    final actionCount = _showLogoutAction ? 3 : 2;
    // Sem seta de voltar na barra (automaticallyImplyLeading: false):
    // a largura do título não reserva espaço para ela.
    var availableWidth =
        MediaQuery.sizeOf(context).width - actionCount * 48 - 32;
    if (availableWidth < 96) availableWidth = 96;
    final painter = TextPainter(
      text: TextSpan(text: title, style: style),
      textDirection: Directionality.of(context),
      // O AppBar limita o scaler do título a 1,34x (spec Material);
      // medir com o scaler cheio (2x) estimava uma barra de 488px
      // num título real de 185px e espremia o corpo da tela até
      // transbordar.
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.34),
    )..layout(maxWidth: availableWidth);
    final needed = painter.height + 24;
    painter.dispose();
    return needed < 56 ? 56 : needed;
  }

  /// Skip link: PRIMEIRA parada de Tab da tela (ordem 0, antes da AppBar).
  /// É um botão de verdade; oculto só visualmente até o foco, quando vira
  /// alvo real de 48px na hora, sem animação (respeita reduzir movimento).
  Widget _buildSkipLink() {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: ClipRect(
        child: SizedBox(
          height: _skipLinkFocused ? 56 : 1,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: ElevatedButton(
              focusNode: _skipLinkFocusNode,
              onFocusChange: (focused) =>
                  _setState(() => _skipLinkFocused = focused),
              onPressed: _focusMainContent,
              style: ButtonStyle(
                minimumSize: const WidgetStatePropertyAll<Size>(Size(88, 48)),
                backgroundColor: WidgetStatePropertyAll<Color>(scheme.primary),
                foregroundColor: WidgetStatePropertyAll<Color>(
                  scheme.onPrimary,
                ),
                side: WidgetStateProperty.resolveWith<BorderSide?>((states) {
                  if (states.contains(WidgetState.focused)) {
                    return BorderSide(color: scheme.onPrimary, width: 3);
                  }
                  return null;
                }),
              ),
              child: const Text(
                'Ir para o conteúdo principal',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Preferências de acessibilidade acessíveis em TODA tela: antes do
  /// login, no dashboard e nas telas profundas autenticadas (onde o
  /// conteúdo SDUI nem sempre traz o caminho até a tela de
  /// preferências). O botão rotulado fica acima do conteúdo, na
  /// mesma posição em qualquer tela (consistência, WCAG 3.2.3).
  Widget _buildPreferencesBar() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: OutlinedButton.icon(
          focusNode: _preferencesButtonFocusNode,
          onPressed: _showAccessibilityPreferences,
          icon: const ExcludeSemantics(child: Icon(Icons.accessibility_new)),
          label: const Text('Preferências de acessibilidade'),
        ),
      ),
    );
  }

  /// "Esqueci minha senha" no login, consistente com a web: lá é um
  /// link para a página que explica que não há recuperação automática
  /// por e-mail e que a administração/coordenação redefine. No app,
  /// o mesmo texto num diálogo (sem inventar fluxo de e-mail que o
  /// servidor não tem). Fica abaixo do formulário, como na web.
  Widget _buildForgotPasswordBar() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: TextButton(
          focusNode: _forgotPasswordFocusNode,
          onPressed: _showForgotPassword,
          child: const Text('Esqueci minha senha'),
        ),
      ),
    );
  }

  Future<void> _showForgotPassword() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Semantics(
          header: true,
          headingLevel: 2,
          child: const Text('Esqueci minha senha'),
        ),
        content: const SingleChildScrollView(
          child: Text(
            'A Acessília ainda não tem recuperação de senha automática '
            'por e-mail. Para redefinir a sua senha, peça ajuda à '
            'administração do sistema ou à coordenação do seu curso, '
            'informando o seu e-mail institucional. Depois da '
            'redefinição, você recebe uma senha temporária, entra '
            'normalmente e troca a senha em Preferências de '
            'Acessibilidade, na seção Senha.',
          ),
        ),
        actions: <Widget>[
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
    // Foco de volta ao link que abriu o diálogo.
    if (mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _forgotPasswordFocusNode.context != null) {
          _forgotPasswordFocusNode.requestFocus();
        }
      });
    }
  }

  /// Diálogo local de preferências (vale pré-login e offline): contraste,
  /// fonte para dislexia, tamanho da fonte com rótulo ao vivo e régua.
  /// Aplica na hora e persiste no aparelho via callback do app.
  Future<void> _showAccessibilityPreferences() async {
    var prefs = _preferences;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            void update(AccessibilityPreferences next) {
              prefs = next;
              setDialogState(() {});
              _applyPreferences(next);
            }

            final scheme = Theme.of(context).colorScheme;
            Widget switchTile({
              required String title,
              required String subtitle,
              required bool value,
              required ValueChanged<bool> onChanged,
              bool autofocus = false,
            }) {
              // Mesmo padrão do AccessibleSwitchTile: UM nó semântico
              // com título, subtítulo, estado ligado/desligado e ação
              // de toque, com o foco de teclado do tile religado
              // nele (AcessiliaFocusLinkedControl com toggled). O
              // SwitchListTile cru deixava um segundo nó focável sem
              // nome (o Switch interno, que não funde); e sem religar
              // o foco, autofocus/Tab pousavam no tile excluído e o
              // leitor ficava silencioso no switch focado (etapa F).
              return AcessiliaFocusLinkedControl(
                label: '$title\n$subtitle',
                hint: null,
                headingLevel: null,
                enabled: true,
                liveRegion: false,
                selected: null,
                isButton: false,
                toggled: value,
                onTap: () => onChanged(!value),
                buildControl: (focusNode) => VisibleFocusOutline(
                  borderRadius: BorderRadius.circular(8),
                  child: SwitchListTile(
                    focusNode: focusNode,
                    autofocus: autofocus,
                    title: Text(title),
                    subtitle: Text(subtitle),
                    value: value,
                    onChanged: onChanged,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    overlayColor: WidgetStateProperty.resolveWith<Color?>((
                      states,
                    ) {
                      if (states.contains(WidgetState.focused)) {
                        return scheme.primary.withValues(alpha: 0.22);
                      }
                      return null;
                    }),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              );
            }

            return AlertDialog(
              // H2: o H1 da tela é o título na AppBar. Semantics não
              // é const (só Semantics.fromProperties é).
              title: Semantics(
                header: true,
                headingLevel: 2,
                child: const Text('Preferências de acessibilidade'),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Valem já nesta tela e ficam salvas neste '
                      'aparelho.',
                    ),
                    const SizedBox(height: 16),
                    switchTile(
                      autofocus: true,
                      title: 'Alto contraste',
                      subtitle: 'Aumenta o contraste das cores',
                      value: prefs.highContrast,
                      onChanged: (value) => update(
                        prefs.copyWith(
                          highContrast: value,
                          contrastMode: value ? 'high' : 'normal',
                        ),
                      ),
                    ),
                    switchTile(
                      title: 'Fonte para dislexia',
                      subtitle: 'Usa a fonte OpenDyslexic',
                      value: prefs.dyslexiaFont,
                      onChanged: (value) =>
                          update(prefs.copyWith(dyslexiaFont: value)),
                    ),
                    switchTile(
                      title: 'Régua de leitura',
                      subtitle:
                          'Linha guia para focar na linha atual '
                          '(Alt+R mostra ou esconde)',
                      value: prefs.readingRuler,
                      onChanged: (value) =>
                          update(prefs.copyWith(readingRuler: value)),
                    ),
                    switchTile(
                      title: 'Régua segue o mouse',
                      subtitle:
                          'Com a régua ligada, ela acompanha o ponteiro. '
                          'Desligue para mover a régua só pelo teclado e '
                          'pelo foco.',
                      value: prefs.rulerFollowsMouse,
                      onChanged: (value) =>
                          update(prefs.copyWith(rulerFollowsMouse: value)),
                    ),
                    switchTile(
                      title: 'Atalhos de teclado',
                      subtitle:
                          'F5 recarrega, F1 e Alt+H mostram a ajuda, '
                          'Alt+1 vai ao conteúdo e Alt+R controla a '
                          'régua. Desligue se essas teclas conflitam '
                          'com outro software que você usa; as ações '
                          'continuam nos botões da tela.',
                      value: prefs.keyboardShortcutsEnabled,
                      onChanged: (value) => update(
                        prefs.copyWith(keyboardShortcutsEnabled: value),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ExcludeSemantics(
                      child: Text(
                        'Tamanho da fonte: ${prefs.fontSize.round()}px',
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    // Nome no próprio Slider (padrão _AccessibleSlider):
                    // Semantics(label:) em volta criava um nó de texto
                    // solto ao lado de um slider só com o valor, sem
                    // nome. "Nome: valor" no label + valor formatado no
                    // semanticFormatterCallback anunciam nome, papel de
                    // slider e valor num nó só.
                    VisibleFocusOutline(
                      borderRadius: BorderRadius.circular(8),
                      child: Slider(
                        value: prefs.fontSize,
                        min: 12,
                        max: 28,
                        divisions: 16,
                        label: 'Tamanho da fonte: ${prefs.fontSize.round()}px',
                        semanticFormatterCallback: (value) =>
                            '${value.round()}px',
                        onChanged: (value) =>
                            update(prefs.copyWith(fontSize: value)),
                      ),
                    ),
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Fechar'),
                ),
              ],
            );
          },
        );
      },
    );
    // Ao fechar, foco de volta ao botão que abriu o diálogo (retoma a
    // navegação de onde a pessoa estava) e anúncio do retorno. Pós-frame:
    // durante a animação de saída o escopo do diálogo ainda detém o foco.
    if (mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_preferencesButtonFocusNode.context != null) {
          _preferencesButtonFocusNode.requestFocus();
        }
        _announce('Preferências de acessibilidade fechadas.');
      });
    }
  }
}
