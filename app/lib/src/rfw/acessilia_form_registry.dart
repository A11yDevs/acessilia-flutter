part of 'acessilia_local_widgets.dart';

// Registro de campos de formulário (validação/foco no submit).
// Etapa 12: extraído de acessilia_local_widgets.dart sem mudar
// comportamento (mesma biblioteca via part).

/// Registro de um campo de formulário montado na tela.
///
/// Permite ao cliente validar todos os campos antes do submit, associar o
/// erro ao campo (via `errorText` do [TextFormField]) e mover o foco para o
/// primeiro campo inválido, na ordem em que os campos aparecem na tela.
class AcessiliaFormFieldRegistration {
  AcessiliaFormFieldRegistration({
    required this.label,
    required this.focusNode,
    required this.validate,
    this.isPassword = false,
    this.isEmail = false,
  });

  /// Rótulo visível do campo (sem o sufixo "(obrigatório)").
  String label;

  /// Tipo real do campo (kind/obscureText), para focar senha/e-mail
  /// mesmo quando o rótulo da tela remota usa outra palavra.
  bool isPassword;
  bool isEmail;

  final FocusNode focusNode;

  /// Valida o valor atual do campo; retorna a mensagem de erro ou null.
  String? Function() validate;

  /// Mostra o erro atual junto do campo (hint + inválido +
  /// texto visível). A página chama no submit para TODOS os
  /// campos inválidos — inclusive os que não são FormField
  /// (grupo de caixas), cujo erro não aparecia no envio.
  void Function()? showError;

  /// Erro de conjunto apontado pela página neste campo (ex.:
  /// término anterior ao início mora no campo de término, com
  /// hint + inválido, não só numa mensagem solta). Null limpa.
  void Function(String? error)? setExternalError;
}

/// Conjunto dos campos de formulário da tela atual, em ordem de montagem
/// (que é a ordem visual/de leitura da tela remota).
class AcessiliaFormRegistry {
  final List<AcessiliaFormFieldRegistration> _fields =
      <AcessiliaFormFieldRegistration>[];

  bool get hasFields => _fields.isNotEmpty;

  void register(AcessiliaFormFieldRegistration field) {
    if (!_fields.contains(field)) _fields.add(field);
  }

  void unregister(AcessiliaFormFieldRegistration field) {
    _fields.remove(field);
  }

  /// Campos inválidos agora, na ordem da tela, com suas mensagens.
  List<({AcessiliaFormFieldRegistration field, String error})>
  get invalidFields {
    final result = <({AcessiliaFormFieldRegistration field, String error})>[];
    for (final field in _fields) {
      final error = field.validate();
      if (error != null) result.add((field: field, error: error));
    }
    return result;
  }

  /// Move o foco para o primeiro campo cujo rótulo contém [needle]
  /// (ex.: "senha" após falha de login). Retorna se encontrou.
  bool focusFieldContaining(String needle) {
    final field = fieldContaining(needle);
    if (field == null) return false;
    field.focusNode.requestFocus();
    return true;
  }

  /// Primeiro campo cujo rótulo contém [needle], ou null.
  AcessiliaFormFieldRegistration? fieldContaining(String needle) {
    final target = needle.toLowerCase();
    for (final field in _fields) {
      if (field.label.toLowerCase().contains(target)) return field;
    }
    return null;
  }

  /// Limpa erros de conjunto de todos os campos (a pessoa mexeu
  /// numa das datas: o erro antigo não vale mais até revalidar).
  void clearExternalErrors() {
    for (final field in _fields) {
      field.setExternalError?.call(null);
    }
  }

  /// Foco no campo de senha (por tipo, com o rótulo como reserva):
  /// após senha errada, a pessoa cai direto onde precisa corrigir.
  bool focusPasswordField() {
    for (final field in _fields) {
      if (field.isPassword) {
        field.focusNode.requestFocus();
        return true;
      }
    }
    return focusFieldContaining('senha') || focusFieldContaining('password');
  }

  /// Foco no campo de e-mail (por tipo, com o rótulo como reserva;
  /// "Email" sem hífen também é encontrado).
  bool focusEmailField() {
    for (final field in _fields) {
      if (field.isEmail) {
        field.focusNode.requestFocus();
        return true;
      }
    }
    return focusFieldContaining('e-mail') || focusFieldContaining('email');
  }
}

/// Escopo que liga os campos locais ao formulário da página: registro para
/// validação/foco e pedido de submit (Enter no campo de senha do login).
class AcessiliaFormScope extends InheritedWidget {
  const AcessiliaFormScope({
    super.key,
    required this.registry,
    this.onSubmitRequested,
    required super.child,
  });

  final AcessiliaFormRegistry registry;

  /// Chamado quando um campo pede o envio do formulário (Enter em campo de
  /// senha ou com `submitOnEnter: true`) sem `onSubmitted` próprio da tela.
  final VoidCallback? onSubmitRequested;

  static AcessiliaFormScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AcessiliaFormScope>();
  }

  @override
  bool updateShouldNotify(AcessiliaFormScope oldWidget) {
    return registry != oldWidget.registry ||
        onSubmitRequested != oldWidget.onSubmitRequested;
  }
}
