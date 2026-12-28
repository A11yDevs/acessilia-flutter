import 'dart:convert';

/// Evento do stream SSE de notificações (`GET
/// /api/v1/notifications/stream`).
///
/// Antes o canal era `StreamController<String>` sem destinatário: os
/// serviços montavam o texto SSE pronto (`event: ...\ndata: {...}`)
/// e a rota envolvia esse texto em outro `jsonEncode`, gerando dupla
/// codificação (`data: "event: ...\n..."`) que nenhum cliente SSE
/// interpreta — e todo usuário autenticado recebia o evento de todo
/// mundo (broadcast sem filtro).
///
/// Agora o evento é tipado e carrega [recipientUserIds]: a rota só
/// entrega a quem está na lista. Lista vazia = ninguém recebe
/// (fail-closed, nunca broadcast). [encode] é o único lugar que
/// monta o frame SSE, com codificação JSON única do payload.
class NotificationSseEvent {
  NotificationSseEvent({
    required this.type,
    required Set<int> recipientUserIds,
    this.title,
    this.message,
    this.data = const <String, Object?>{},
  }) : recipientUserIds = Set<int>.unmodifiable(recipientUserIds);

  /// Tipo do evento (`notification`, `review.concluded`, ...), vai
  /// tanto na linha `event:` quanto no campo `type` do payload, para
  /// o cliente não depender de uma fonte só.
  final String type;

  /// Quem pode receber. A rota compara com o usuário da sessão do
  /// stream; nenhum outro usuário vê título, mensagem ou dados.
  final Set<int> recipientUserIds;

  /// Título/mensagem prontos para anúncio ao leitor de tela no
  /// cliente (pt-BR, sem código interno).
  final String? title;
  final String? message;

  /// Dados estruturados do evento (ids, status), sem segredo.
  final Map<String, Object?> data;

  static int _sequence = 0;

  /// Id único do evento nesta instância do servidor, para o cliente
  /// deduplicar reentrega após reconexão.
  final String id =
      '${DateTime.now().toUtc().microsecondsSinceEpoch}-${_sequence++}';

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'type': type,
    if (title != null) 'title': title,
    if (message != null) 'message': message,
    ...data,
  };

  /// Frame SSE completo, codificação única:
  /// `event: <type>\ndata: {json}\n\n`.
  String encode() => 'event: $type\ndata: ${jsonEncode(toJson())}\n\n';
}
