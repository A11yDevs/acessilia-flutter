import 'dart:convert';
import 'dart:io';

import 'package:acessilia_sdui_server/src/screens/screen_builders.dart';

/// Gera as fixtures das 42 telas SDUI consumidas pelos testes de
/// semântica do cliente (`app/test/fixtures/sdui_screens.json`).
///
/// As fixtures são GERADAS a partir do servidor de verdade
/// ([ScreenBuilders.buildScreen] com query params e `data`
/// representativos, no mesmo formato que `sdui_routes.dart` injeta:
/// `state`/`listState`/`errorMessage`/`items`/`form`, com `item.label`
/// composto como nas rotas). Não são rfwtxt escritos à mão: se uma tela
/// mudar no servidor, `sdui_fixtures_sync_test.dart` falha até a
/// fixture ser regenerada com:
///
///   cd server && dart test/sdui_fixture_data.dart
///
/// LIMITE HONESTO: os dados são representativos, não vêm do banco nem
/// das rotas HTTP (sem servidor no teste). O formato e os textos de
/// `label` imitam `screenData()` em `sdui_routes.dart`; se o formato
/// dos itens mudar lá sem mudar aqui, a fixture pode ficar otimista —
/// por isso os valores abaixo copiam as composições das rotas.
///
/// Variantes por tela: `ready` sempre; `loading`/`error`/`empty`
/// quando o rfwtxt tem esse caso no `switch data.state`; `listEmpty`
/// quando há `switch data.listState`; `errorAnonymous` junto de
/// `error` (`errorAction: login`: botão "Entrar", sem loop de retry).

/// As 42 telas do switch de [ScreenBuilders.buildScreen]. O teste de
/// sincronia confere esta lista contra o código-fonte, para tela nova
/// não ficar fora da cobertura de semântica em silêncio.
const List<String> sduiFixtureScreenIds = <String>[
  'home',
  'dashboard',
  'preferences',
  'materials',
  'material_detail',
  'tts_player',
  'login',
  'details',
  'form',
  'courses',
  'course_detail',
  'classes',
  'enrollments',
  'reviews',
  'review_compare',
  'certificates',
  'certificate_detail',
  'accessibility_requests',
  'notifications',
  'subjects',
  'forbidden',
  'not_found',
  'admin_institutions',
  'admin_institutions_form',
  'admin_campuses',
  'admin_campuses_form',
  'admin_departments',
  'admin_departments_form',
  'admin_academic_periods',
  'admin_academic_periods_form',
  'admin_roles',
  'admin_roles_form',
  'admin_permissions',
  'admin_users',
  'admin_users_form',
  'admin_user_roles',
  'admin_audit_logs',
  'admin_processing_jobs',
  'admin_backups',
  'admin_system_config',
  'admin_lbi_report',
  'code_reader',
];

const Map<String, String> _queryParams = <String, String>{
  'id': '42',
  'userId': '7',
  'userName': 'Maria Silva',
  'role': 'DISCENTE',
  'courseId': '3',
  'classId': '5',
  'materialId': '42',
  'certificateId': '9',
  'institutionId': '1',
  'campusId': '2',
  'departmentId': '4',
  'module': 'materials',
  'targetUserId': '11',
  'limit': '20',
  'offset': '0',
};

/// Formulário preenchido representativo (união dos campos das telas).
/// Valores distintos entre si e dos rótulos, para o teste de leitura
/// duplicada não acusar falso positivo por dado repetido.
Map<String, Object> _form() => <String, Object>{
  'id': '42',
  'code': 'UFG-01',
  'name': 'Universidade Federal de Goiás',
  'city': 'Goiânia',
  'state': 'GO',
  'startDate': '2026-02-01',
  'endDate': '2026-06-30',
  'description': 'Necessito do material em formato acessível para leitura.',
  'email': 'maria.silva@ufg.br',
  'password': '',
  'status': 'Ativo',
  'institutionId': '1',
  'campusId': '2',
  'departmentId': '4',
  'roleCodes': 'PROFESSOR, REVISOR',
  'institutionName': 'Universidade Federal de Goiás',
  'campusName': 'Campus Goiânia',
  'isActive': true,
  'isSystem': false,
  'type': 'Leitor de tela',
  'materialId': '42',
  'message': 'Gostei muito da experiência com o aplicativo.',
  'reviewNotes': 'Descrições das figuras conferidas uma a uma.',
  'highContrast': true,
  'dyslexiaFont': false,
  'readingRuler': true,
  'contrastMode': 'high',
  'fontSize': 18.0,
  'preferredDownloadFormat': 'HTML',
  'botAcessWebhookUrl': 'https://exemplo.br/webhook-bot',
  'sduiBaseUrl': 'https://exemplo.br/app-sdui',
};

/// Dois itens representativos por tela de lista, com os mesmos campos
/// e composições de `label` de `screenData()` em `sdui_routes.dart`.
/// Dois (não um) para expor também botões repetidos por item
/// (ex.: dois "Abrir" sem dizer o que abrem).
List<Map<String, Object>> _itemsFor(String screenId) {
  switch (screenId) {
    case 'materials':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '42',
          'title': 'Cálculo Diferencial e Integral',
          'description': 'Apostila com exercícios resolvidos e gabarito.',
          'subjectLabel': 'Disciplina de Matemática',
          'metaLabel': 'Status: Processado',
          'openLabel': 'Abrir Cálculo Diferencial e Integral',
          'listenState': 'ready',
          'listenLabel': 'Ouvir Cálculo Diferencial e Integral',
          'requestLabel':
              'Solicitar acessibilidade para Cálculo Diferencial e Integral',
          'downloadState': 'ready',
          'downloadLabel':
              'Baixar em HTML acessível (seu formato preferido) — '
              'Cálculo Diferencial e Integral',
          'downloadUrl': '/api/v1/materials/42/download?format=html',
          'downloadFilename': 'Cálculo_Diferencial_e_Integral.html',
          'label':
              'Cálculo Diferencial e Integral, Disciplina de Matemática, '
              'status PROCESSADO',
        },
        <String, Object>{
          'id': '43',
          'title': 'História do Brasil Colonial',
          'description': 'Texto-base sobre o período colonial brasileiro.',
          'subjectLabel': 'Disciplina de História',
          'metaLabel': 'Status: Pendente',
          'openLabel': 'Abrir História do Brasil Colonial',
          'listenState': 'ready',
          'listenLabel': 'Ouvir História do Brasil Colonial',
          'requestLabel':
              'Solicitar acessibilidade para História do Brasil Colonial',
          'downloadState': 'ready',
          'downloadLabel':
              'Baixar em HTML acessível (seu formato preferido) — '
              'História do Brasil Colonial',
          'downloadUrl': '/api/v1/materials/43/download?format=html',
          'downloadFilename': 'História_do_Brasil_Colonial.html',
          'label':
              'História do Brasil Colonial, Disciplina de História, '
              'status PENDENTE',
        },
      ];
    case 'courses':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '3',
          'name': 'Ciência da Computação',
          'description': 'Presencial - 8 semestres - Instituto de Informática',
          'codeLabel': 'Código: CC-2026',
          'metaLabel': 'Ativo',
          'openLabel': 'Abrir Ciência da Computação',
          'label':
              'Ciência da Computação, código CC-2026, Presencial - '
              '8 semestres - Instituto de Informática',
        },
        <String, Object>{
          'id': '4',
          'name': 'Engenharia de Software',
          'description': 'Híbrido - 10 semestres - Instituto de Informática',
          'codeLabel': 'Código: ES-2026',
          'metaLabel': 'Ativo',
          'openLabel': 'Abrir Engenharia de Software',
          'label':
              'Engenharia de Software, código ES-2026, Híbrido - '
              '10 semestres - Instituto de Informática',
        },
      ];
    case 'course_detail':
    case 'classes':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '5',
          'name': 'Algoritmos e Estruturas de Dados',
          'subtitle': 'Professor: Ana Beatriz Souza - Segundas às 8h',
          'viewLabel': 'Ver turma Algoritmos e Estruturas de Dados',
          'enrollmentsLabel': 'Matrículas de Algoritmos e Estruturas de Dados',
          'label':
              'Algoritmos e Estruturas de Dados, turma A1, '
              'professor Ana Beatriz Souza',
        },
        <String, Object>{
          'id': '6',
          'name': 'Banco de Dados Relacionais',
          'subtitle': 'Professor: Carlos Eduardo Lima - Quartas às 10h',
          'viewLabel': 'Ver turma Banco de Dados Relacionais',
          'enrollmentsLabel': 'Matrículas de Banco de Dados Relacionais',
          'label':
              'Banco de Dados Relacionais, turma B2, '
              'professor Carlos Eduardo Lima',
        },
      ];
    case 'enrollments':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '21',
          'title': 'Maria Silva',
          'subtitle': 'Matrícula em 10/02/2026',
          'statusLabel': 'Ativa',
          'label': 'Maria Silva, status ATIVA',
        },
        <String, Object>{
          'id': '22',
          'title': 'João Pedro Santos',
          'subtitle': 'Matrícula em 11/02/2026',
          'statusLabel': 'Trancada',
          'label': 'João Pedro Santos, status TRANCADA',
        },
      ];
    case 'reviews':
      // Histórico (concluídas), como a rota compõe: título do
      // material, decisão, justificativa e revisor/data.
      return <Map<String, Object>>[
        <String, Object>{
          'id': '31',
          'title': 'Geometria Analítica',
          'statusLabel': 'Aprovado',
          'comment': 'Material bem estruturado e com boa descrição.',
          'createdLabel': 'Revisão de Fernanda Oliveira em 01/03/2026',
          'label': 'Geometria Analítica, status APROVADO',
        },
        <String, Object>{
          'id': '32',
          'title': 'Física Experimental',
          'statusLabel': 'Correção solicitada',
          'comment': 'Faltam descrições nas figuras do capítulo dois.',
          'createdLabel': 'Revisão de Rafael Almeida em 02/03/2026',
          'label': 'Física Experimental, status CORRECAO_SOLICITADA',
        },
      ];
    case 'certificates':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '9',
          'title': 'Certificado do curso de Libras',
          'subtitle': 'Emitido em 15/01/2026',
          'viewLabel': 'Ver Certificado do curso de Libras',
          'label': 'Certificado do curso de Libras, emitido em 2026-01-15',
        },
        <String, Object>{
          'id': '10',
          'title': 'Certificado da oficina de Braille',
          'subtitle': 'Emitido em 20/01/2026',
          'viewLabel': 'Ver Certificado da oficina de Braille',
          'label': 'Certificado da oficina de Braille, emitido em 2026-01-20',
        },
      ];
    case 'accessibility_requests':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '51',
          'title': 'Apostila de Física Moderna',
          'subtitle': 'Solicitado em 05/03/2026',
          'statusLabel': 'Solicitada',
          'statusActions': <Map<String, Object>>[
            {
              'label':
                  'Marcar solicitação de Apostila de Física Moderna '
                  'como em atendimento',
              'endpoint':
                  '/api/v1/solicitacoes/status?id=51&status=EM_ATENDIMENTO',
            },
            {
              'label':
                  'Marcar solicitação de Apostila de Física Moderna '
                  'como concluída',
              'endpoint': '/api/v1/solicitacoes/status?id=51&status=CONCLUIDA',
            },
          ],
          'label': 'Apostila de Física Moderna, status SOLICITADA',
        },
        <String, Object>{
          'id': '52',
          'title': 'Slides de Química Orgânica',
          'subtitle': 'Solicitado em 06/03/2026',
          'statusLabel': 'Concluída',
          'statusActions': <Map<String, Object>>[],
          'label': 'Slides de Química Orgânica, status CONCLUIDA',
        },
      ];
    case 'notifications':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '61',
          'title': 'Material processado',
          'message': 'Seu material de cálculo já está disponível. (não lida)',
          'createdLabel': '07/03/2026',
          'readLabel': 'Não lida',
          'iconCode': 57534,
          'iconColor': 4280391411,
          'label': 'Material processado, não lida',
        },
        <String, Object>{
          'id': '62',
          'title': 'Nova turma disponível',
          'message': 'A turma de algoritmos foi aberta para matrícula.',
          'createdLabel': '08/03/2026',
          'readLabel': 'Lida',
          'iconCode': 57681,
          'iconColor': 4288585374,
          'label': 'Nova turma disponível, lida',
        },
      ];
    case 'subjects':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '13',
          'name': 'Algoritmos e Estruturas de Dados',
          'subtitle':
              'Código: INF101 - Instituto de Informática - '
              'Carga horária: 64 horas',
          'classesLabel': 'Ver turmas de Algoritmos e Estruturas de Dados',
          'label': 'Algoritmos e Estruturas de Dados, código INF101',
        },
        <String, Object>{
          'id': '14',
          'name': 'Banco de Dados Relacionais',
          'subtitle':
              'Código: INF202 - Instituto de Informática - '
              'Carga horária: 64 horas',
          'classesLabel': 'Ver turmas de Banco de Dados Relacionais',
          'label': 'Banco de Dados Relacionais, código INF202',
        },
      ];
    case 'admin_institutions':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '1',
          'name': 'Universidade Federal de Goiás',
          'subtitle': 'Código: UFG - Ativa',
          'editLabel': 'Editar Universidade Federal de Goiás',
          'label': 'Universidade Federal de Goiás, código UFG, Ativa',
        },
        <String, Object>{
          'id': '2',
          'name': 'Instituto Federal de Goiás',
          'subtitle': 'Código: IFG - Inativa',
          'editLabel': 'Editar Instituto Federal de Goiás',
          'label': 'Instituto Federal de Goiás, código IFG, Inativa',
        },
      ];
    case 'admin_campuses':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '2',
          'name': 'Campus Samambaia',
          'subtitle': 'Código: SAM - Goiânia/GO - Ativo',
          'editLabel': 'Editar Campus Samambaia',
          'label': 'Campus Samambaia, código SAM, Goiânia/GO, Ativo',
        },
        <String, Object>{
          'id': '3',
          'name': 'Campus Colemar Natal e Silva',
          'subtitle': 'Código: CNS - Goiânia/GO - Ativo',
          'editLabel': 'Editar Campus Colemar Natal e Silva',
          'label':
              'Campus Colemar Natal e Silva, código CNS, Goiânia/GO, Ativo',
        },
      ];
    case 'admin_departments':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '4',
          'name': 'Instituto de Informática',
          'subtitle': 'Código: INF - Ativo',
          'editLabel': 'Editar Instituto de Informática',
          'label': 'Instituto de Informática, código INF, Ativo',
        },
        <String, Object>{
          'id': '5',
          'name': 'Instituto de Matemática e Estatística',
          'subtitle': 'Código: IME - Ativo',
          'editLabel': 'Editar Instituto de Matemática e Estatística',
          'label': 'Instituto de Matemática e Estatística, código IME, Ativo',
        },
      ];
    case 'admin_academic_periods':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '71',
          'name': '2026.1',
          'subtitle': 'Início: 01/02/2026 - Fim: 30/06/2026',
          'statusLabel': 'Ativo',
          'editLabel': 'Editar período 2026.1',
          'label': 'Período 2026.1, Ativo',
        },
        <String, Object>{
          'id': '72',
          'name': '2026.2',
          'subtitle': 'Início: 01/08/2026 - Fim: 15/12/2026',
          'statusLabel': 'Inativo',
          'editLabel': 'Editar período 2026.2',
          'label': 'Período 2026.2, Inativo',
        },
      ];
    case 'admin_roles':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '81',
          'name': 'Administrador do sistema',
          'subtitle': 'Código: ADMIN - Acesso total à plataforma',
          'editLabel': 'Editar Administrador do sistema',
          'statusLabel': 'Do sistema',
          'label': 'Administrador do sistema, código ADMIN, Sistema',
        },
        <String, Object>{
          'id': '82',
          'name': 'Aluno da graduação',
          'subtitle': 'Código: DISCENTE - Acesso aos materiais do curso',
          'editLabel': 'Editar Aluno da graduação',
          'statusLabel': 'Personalizada',
          'label': 'Aluno da graduação, código DISCENTE, Custom',
        },
      ];
    case 'admin_permissions':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '91',
          'name': 'Visualizar materiais',
          'subtitle': 'Código: materiais.visualizar - Módulo: materials',
          'infoLabel': 'Permissão materiais.visualizar',
          'label': 'Visualizar materiais, código materiais.visualizar',
        },
        <String, Object>{
          'id': '92',
          'name': 'Gerenciar usuários',
          'subtitle': 'Código: usuarios.gerenciar - Módulo: users',
          'infoLabel': 'Permissão usuarios.gerenciar',
          'label': 'Gerenciar usuários, código usuarios.gerenciar',
        },
      ];
    case 'admin_users':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '7',
          'name': 'Maria Silva',
          'subtitle': 'maria.silva@ufg.br - Ativo',
          'editLabel': 'Editar Maria Silva',
          'rolesLabel': 'Funções de Maria Silva',
          'label': 'Maria Silva, maria.silva@ufg.br, status Ativo',
        },
        <String, Object>{
          'id': '8',
          'name': 'João Pedro Santos',
          'subtitle': 'joao.santos@ufg.br - Inativo',
          'editLabel': 'Editar João Pedro Santos',
          'rolesLabel': 'Funções de João Pedro Santos',
          'label': 'João Pedro Santos, joao.santos@ufg.br, status Inativo',
        },
      ];
    case 'admin_user_roles':
      return <Map<String, Object>>[
        <String, Object>{
          'name': 'Estudante',
          'userName': 'Maria Silva',
          'subtitle': 'Função de Maria Silva - código: DISCENTE',
          'removeLabel': 'Remover Estudante de Maria Silva',
          'removeEndpoint':
              '/api/v1/admin/user-roles/remove'
              '?targetUserId=11&roleCode=DISCENTE',
          'label': 'Role DISCENTE',
        },
        <String, Object>{
          'name': 'Revisor de Acessibilidade',
          'userName': 'Maria Silva',
          'subtitle': 'Função de Maria Silva - código: REVISOR',
          'removeLabel': 'Remover Revisor de Acessibilidade de Maria Silva',
          'removeEndpoint':
              '/api/v1/admin/user-roles/remove'
              '?targetUserId=11&roleCode=REVISOR',
          'label': 'Role REVISOR',
        },
      ];
    case 'admin_audit_logs':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '101',
          'title': 'Maria Silva — Entrou no sistema',
          'subtitle': '09/03/2026 às 08:00',
          'indexLabel': '1',
          'label': 'Log 1, Maria Silva, LOGIN',
        },
        <String, Object>{
          'id': '102',
          'title': 'João Pedro Santos — Update user',
          'subtitle': '09/03/2026 às 09:30',
          'indexLabel': '2',
          'label': 'Log 2, João Pedro Santos, UPDATE_USER',
        },
      ];
    case 'admin_processing_jobs':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '111',
          'title': 'Processamento job-externo-111',
          'subtitle': 'Versão do material: 3',
          'statusLabel': 'Concluído',
          'label': 'Job job-externo-111, status CONCLUIDO',
        },
        <String, Object>{
          'id': '112',
          'title': 'Processamento job-externo-112',
          'subtitle': 'Versão do material: 1',
          'statusLabel': 'Falhou',
          'label': 'Job job-externo-112, status FALHOU',
        },
      ];
    case 'admin_backups':
      return <Map<String, Object>>[
        <String, Object>{
          'id': '121',
          'title': 'backup-2026-03-01.zip',
          'subtitle': 'Tamanho: 128 MB - 01/03/2026',
          'downloadLabel': 'Baixar backup backup-2026-03-01.zip',
          'downloadUrl': '/api/v1/admin/backups/121/download',
          'label': 'Backup backup-2026-03-01.zip, 128 MB',
        },
        <String, Object>{
          'id': '122',
          'title': 'backup-2026-03-08.zip',
          'subtitle': 'Tamanho: 132 MB - 08/03/2026',
          'downloadLabel': 'Baixar backup backup-2026-03-08.zip',
          'downloadUrl': '/api/v1/admin/backups/122/download',
          'label': 'Backup backup-2026-03-08.zip, 132 MB',
        },
      ];
    default:
      return const <Map<String, Object>>[];
  }
}

/// Dados representativos injetados na tela (como a camada de rotas).
Map<String, Object> _dataFor(String screenId, String variant) {
  final data = <String, Object>{
    'state': 'ready',
    'listState': 'ready',
    'errorMessage': 'Falha representativa ao carregar os dados da tela.',
    'items': _itemsFor(screenId),
    'form': _form(),
    // Telas de detalhe / player.
    'materialTitle': 'Cálculo Diferencial e Integral',
    'materialText': 'Capítulo um: limites e continuidade das funções reais.',
    'subjectLabel': 'Disciplina de Matemática',
    'description': 'Apostila com exercícios resolvidos e gabarito comentado.',
    'courseName': 'Ciência da Computação',
    'codeLabel': 'Código do curso: CC-2026',
    'certificateTitle': 'Certificado do curso de Libras',
    'issuedLabel': 'Emitido em: 2026-01-15',
    'heading': 'Bem-vindo, Maria Silva',
    'roleLabel': 'Perfil: DISCENTE',
    'versionLabel': 'Versão do Sistema: 1.0.0',
    'environmentLabel': 'Ambiente: production',
    'debugLabel': 'Debug Mode: Não',
  };
  if (screenId == 'home') {
    // Home pública (anônima), como a rota compõe sem sessão: o
    // heading genérico acima é do dashboard, não das boas-vindas.
    data.addAll(<String, Object>{
      'authState': 'anonymous',
      'heading': 'Bem-vindo à Acessília',
      'subheading': 'Transformando documentos. Gerando acessibilidade.',
    });
  }
  if (screenId == 'dashboard') {
    // Menu completo (usuário com todas as permissões), como a rota
    // compõe para um administrador.
    data.addAll(<String, Object>{
      'menuItems': <Map<String, Object>>[
        {'screenId': 'materials', 'label': 'Materiais Acadêmicos'},
        {'screenId': 'courses', 'label': 'Meus Cursos'},
        {'screenId': 'subjects', 'label': 'Disciplinas'},
        {'screenId': 'notifications', 'label': 'Notificações'},
        {'screenId': 'reviews', 'label': 'Avaliações'},
        {'screenId': 'certificates', 'label': 'Certificados'},
        {
          'screenId': 'accessibility_requests',
          'label': 'Solicitações de Acessibilidade',
        },
        {'screenId': 'code_reader', 'label': 'Leitor de código acessível'},
        {'screenId': 'preferences', 'label': 'Preferências de Acessibilidade'},
        {
          'screenId': 'details',
          'label': 'Sobre a acessibilidade do aplicativo',
        },
      ],
      'adminMenuItems': <Map<String, Object>>[
        {'screenId': 'admin_institutions', 'label': 'Instituições'},
        {'screenId': 'admin_campuses', 'label': 'Campi'},
        {'screenId': 'admin_departments', 'label': 'Departamentos'},
        {'screenId': 'admin_academic_periods', 'label': 'Períodos Acadêmicos'},
        {'screenId': 'admin_roles', 'label': 'Funções'},
        {'screenId': 'admin_permissions', 'label': 'Permissões'},
        {'screenId': 'admin_users', 'label': 'Usuários'},
        {'screenId': 'admin_audit_logs', 'label': 'Logs de Auditoria'},
        {
          'screenId': 'admin_lbi_report',
          'label': 'Relatório de Conformidade LBI',
        },
        {
          'screenId': 'admin_processing_jobs',
          'label': 'Processamentos de Materiais',
        },
        {'screenId': 'admin_backups', 'label': 'Backups do Sistema'},
        {
          'screenId': 'admin_system_config',
          'label': 'Configurações do Sistema',
        },
      ],
      'adminMenuState': 'ready',
    });
  }
  if (screenId == 'tts_player') {
    // Blocos estruturados como a rota compõe do HTML processado
    // (cabeçalho já sob o H2 do título, sem repetir o título).
    data['materialBlocks'] = <Map<String, Object>>[
      {'kind': 'heading', 'text': 'Capítulo um', 'level': 3},
      {
        'kind': 'paragraph',
        'text': 'Limites e continuidade das funções reais.',
      },
      {
        'kind': 'paragraph',
        'text':
            'Um limite descreve o comportamento da função perto de um ponto.',
      },
    ];
  }
  if (screenId == 'forbidden') {
    data.addAll(<String, Object>{
      'state': 'error',
      'errorKind': 'forbidden',
      'errorAction': 'none',
      'errorMessage':
          'Você não tem permissão para acessar esta tela. '
          'Se você acha que isso é um erro, fale com a administração.',
      'authState': 'authenticated',
    });
  }
  if (screenId == 'not_found') {
    data.addAll(<String, Object>{
      'state': 'error',
      'errorKind': 'not_found',
      'errorAction': 'none',
      'errorMessage':
          'O que você procura não existe ou foi movido. '
          'Confira o caminho ou use uma das opções abaixo.',
      'authState': 'authenticated',
    });
  }
  if (screenId == 'materials' || screenId == 'material_detail') {
    data['canRequestState'] = 'ready';
  }
  if (screenId == 'material_detail') {
    // Botões de download por formato, preferido primeiro/destacado,
    // como materialDownloadOptions() compõe nas rotas.
    data.addAll(<String, Object>{
      'downloadState': 'ready',
      'listenState': 'ready',
      'statusMessage': '',
      // Detalhe rico (etapa 13), como richDetailScreenData compõe.
      'imagesState': 'ready',
      'imagesNotice': '',
      'imagesNoticeState': 'none',
      'imagesEmptyLabel': '',
      'images': <Map<String, Object>>[
        {
          'heading': 'Imagem 1',
          'description':
              'Gráfico de barras com as vendas subindo de janeiro '
              'a junho.',
          'provenanceLabel':
              'Origem da descrição da imagem 1: descrição revisada '
              'por pessoa.',
        },
        {
          'heading': 'Imagem 2',
          'description':
              'Diagrama do ciclo da água com setas entre o rio, '
              'as nuvens e a chuva.',
          'provenanceLabel':
              'Origem da descrição da imagem 2: descrição '
              'automática ainda não revisada.',
        },
      ],
      'formulasState': 'ready',
      'formulasNotice': '',
      'formulasNoticeState': 'none',
      'formulasEmptyLabel': '',
      'formulas': <Map<String, Object>>[
        {
          'heading': 'Fórmula 1',
          'original': 'f(x) = x² + 2x + 1',
          'spokenLabel':
              'Lê-se a fórmula 1: f de x igual a x ao quadrado '
              'mais 2 vezes x mais 1.',
        },
        {
          'heading': 'Fórmula 2',
          'original': r'\frac{a+b}{2}',
          'spokenLabel': 'Lê-se a fórmula 2: a mais b sobre 2.',
        },
      ],
      'compareState': 'ready',
      'compareLabel': 'Comparar versões deste material',
      'downloadOptions': <Map<String, Object>>[
        {
          'format': 'html',
          'label': 'Baixar em HTML acessível (seu formato preferido)',
          'url': '/api/v1/materials/42/download?format=html',
          'filename': 'Cálculo_Diferencial_e_Integral.html',
          'kind': 'preferred',
        },
        {
          'format': 'txt',
          'label': 'Baixar em TXT (texto simples)',
          'url': '/api/v1/materials/42/download?format=txt',
          'filename': 'Cálculo_Diferencial_e_Integral.txt',
          'kind': 'other',
        },
        {
          'format': 'docx',
          'label': 'Baixar em DOCX (Word)',
          'url': '/api/v1/materials/42/download?format=docx',
          'filename': 'Cálculo_Diferencial_e_Integral.docx',
          'kind': 'other',
        },
        {
          'format': 'pdf_ua',
          'label': 'Baixar em PDF acessível',
          'url': '/api/v1/materials/42/download?format=pdf_ua',
          'filename': 'Cálculo_Diferencial_e_Integral.pdf',
          'kind': 'other',
        },
        {
          'format': 'mp3',
          'label': 'Baixar em MP3 (áudio)',
          'url': '/api/v1/materials/42/download?format=mp3',
          'filename': 'Cálculo_Diferencial_e_Integral.mp3',
          'kind': 'other',
        },
        {
          'format': 'zip',
          'label': 'Baixar em ZIP (todos os formatos)',
          'url': '/api/v1/materials/42/download?format=zip',
          'filename': 'Cálculo_Diferencial_e_Integral.zip',
          'kind': 'other',
        },
      ],
    });
  }
  if (screenId == 'admin_users') {
    data['createUserState'] = 'ready';
  }
  if (screenId == 'admin_user_roles') {
    // Como a rota compõe: a tela nomeia a usuária em tudo.
    data.addAll(<String, Object>{
      'targetUserName': 'Maria Silva',
      'targetUserHeading': 'Funções de Maria Silva',
      'targetUserLabel': 'Usuário: Maria Silva (maria.silva@ufg.br)',
      'emptyRolesLabel': 'Maria Silva não possui funções atribuídas.',
      'addRoleHeading': 'Adicionar função a Maria Silva',
      'addRoleLabel': 'Adicionar a função selecionada a Maria Silva',
    });
  }
  if (screenId == 'admin_campuses_form') {
    // Nome do campus distinto da instituição selecionada: o _form()
    // genérico usa o nome da instituição, e os dois campos juntos
    // na tela acusariam leitura duplicada por dado repetido.
    (data['form']! as Map<String, Object>)['name'] = 'Campus Samambaia';
  }
  if (screenId == 'admin_campuses_form' ||
      screenId == 'admin_academic_periods_form') {
    data['institutionOptions'] = <Map<String, Object>>[
      {
        'value': 'Universidade Federal de Goiás',
        'label': 'Universidade Federal de Goiás (UFG)',
      },
      {
        'value': 'Instituto Federal de Goiás',
        'label': 'Instituto Federal de Goiás (IFG)',
      },
    ];
  }
  if (screenId == 'admin_departments_form') {
    data['campusOptions'] = <Map<String, Object>>[
      {'value': 'Campus Goiânia', 'label': 'Campus Goiânia (GOI)'},
      {'value': 'Campus Aparecida', 'label': 'Campus Aparecida (APA)'},
    ];
  }
  if (screenId == 'reviews') {
    // Fila PROCESSADO + em andamento com ações de conclusão, como
    // a rota compõe para quem avalia e aprova.
    data.addAll(<String, Object>{
      'queueState': 'ready',
      'queueItems': <Map<String, Object>>[
        <String, Object>{
          'id': '51',
          'title': 'Cálculo Diferencial e Integral',
          'subtitle':
              'Aguardando revisão - Disciplina de Matemática - '
              'Professor: Carlos Eduardo Lima - '
              'Processado em 03/03/2026',
          'statusLabel': 'Aguardando revisão',
          'startLabel': 'Iniciar revisão de Cálculo Diferencial e Integral',
          'startEndpoint': '/api/v1/reviews/iniciar?materialVersionId=61',
          'materialId': '51',
          'compareLabel': 'Comparar versões de Cálculo Diferencial e Integral',
          'compareState': 'ready',
        },
        <String, Object>{
          'id': '52',
          'title': 'História do Brasil Colonial',
          'subtitle':
              'Aguardando revisão - Disciplina de História - '
              'Professor: Ana Beatriz Souza - '
              'Processado em 04/03/2026',
          'statusLabel': 'Aguardando revisão',
          'startLabel': 'Iniciar revisão de História do Brasil Colonial',
          'startEndpoint': '/api/v1/reviews/iniciar?materialVersionId=62',
          'materialId': '52',
          'compareLabel': 'Comparar versões de História do Brasil Colonial',
          'compareState': 'ready',
        },
      ],
      'activeState': 'ready',
      'activeItems': <Map<String, Object>>[
        <String, Object>{
          'id': '71',
          'title': 'Algoritmos e Estruturas de Dados',
          'subtitle':
              'Em revisão - Revisor: Ana Beatriz Souza - '
              'iniciada em 05/03/2026',
          'statusLabel': 'Em revisão',
          'supersededNotice': '',
          'supersededNoticeState': 'none',
          'materialId': '53',
          'compareLabel':
              'Comparar versões de Algoritmos e Estruturas de Dados',
          'compareState': 'ready',
          'concludeActions': <Map<String, Object>>[
            <String, Object>{
              'label': 'Aprovar Algoritmos e Estruturas de Dados',
              'decisionLabel': 'aprovar e publicar',
              'endpoint':
                  '/api/v1/reviews/concluir?reviewId=71&status=APROVADO',
            },
            <String, Object>{
              'label': 'Reprovar Algoritmos e Estruturas de Dados',
              'decisionLabel': 'reprovar',
              'endpoint':
                  '/api/v1/reviews/concluir?reviewId=71&status=REPROVADO',
            },
            <String, Object>{
              'label': 'Solicitar correção de Algoritmos e Estruturas de Dados',
              'decisionLabel': 'solicitar correção de',
              'endpoint':
                  '/api/v1/reviews/concluir?reviewId=71'
                  '&status=CORRECAO_SOLICITADA',
            },
          ],
        },
      ],
      'historyState': 'ready',
      'canEvaluateState': 'ready',
      'canConcludeState': 'ready',
      'concludeNotice': '',
      'concludeNoticeState': 'none',
      'emptyMessage':
          'Não há materiais aguardando revisão nem revisões registradas.',
    });
  }
  if (screenId == 'accessibility_requests') {
    // Material pré-selecionado + opções de escolha.
    data.addAll(<String, Object>{
      'selectedMaterialId': '42',
      'selectedMaterialState': 'ready',
      'selectedMaterialLabel':
          'Material selecionado: Cálculo Diferencial e Integral (código 42)',
      'materialOptions': <Map<String, Object>>[
        {
          'id': '42',
          'selected': true,
          'label': 'Cálculo Diferencial e Integral (selecionado)',
        },
        {
          'id': '43',
          'selected': false,
          'label': 'Selecionar História do Brasil Colonial',
        },
      ],
      'materialPickerState': 'ready',
      'canCreateState': 'ready',
      'canManageState': 'ready',
      'heading': 'Fila de solicitações de acessibilidade',
      'emptyLabel': 'A fila está vazia no momento.',
    });
  }
  if (screenId == 'review_compare') {
    // Como reviewCompareScreenData compõe: resumo, metadados e
    // linhas nomeando versão e número.
    data.addAll(<String, Object>{
      'heading': 'Comparar versões de Cálculo Diferencial e Integral',
      'summaryLabel':
          'Da versão 1 para a versão 2: 2 linhas adicionadas, '
          '1 linhas removidas, 40 linhas sem alteração e '
          '2 itens de metadado mudaram.',
      'metadataState': 'ready',
      'metadataEmptyLabel': '',
      'metadataItems': <Map<String, Object>>[
        {'label': 'Nome do arquivo: de calculo-v1.html para calculo-v2.html.'},
        {'label': 'Tamanho do arquivo: de 12,0 KB para 15,5 KB.'},
      ],
      'changesState': 'ready',
      'changesEmptyLabel': '',
      'changesNotice': '',
      'changesNoticeState': 'none',
      'changeItems': <Map<String, Object>>[
        {
          'heading': 'Linha adicionada na versão 2, linha 5',
          'text': 'O limite lateral esquerdo também existe neste ponto.',
        },
        {
          'heading': 'Linha removida da versão 1, linha 3',
          'text': 'Texto antigo sobre limites que saiu na revisão.',
        },
      ],
      'optionsState': 'ready',
      'compareOptions': <Map<String, Object>>[
        {
          'v1': '1',
          'v2': '2',
          'label':
              'Comparar a versão 1 com a versão 2 (mais recente) '
              '— comparação atual',
        },
      ],
    });
  }
  if (screenId == 'admin_lbi_report') {
    // Como lbiReportScreenData compõe a partir de lbiReportData.
    data.addAll(<String, Object>{
      'heading': 'Conformidade com a Lei Brasileira de Inclusão',
      'periodLabel':
          'Instituição: Todas as Instituições. Período: Todo o período.',
      'metricItems': <Map<String, Object>>[
        {'label': 'Total de materiais: 120'},
        {'label': 'Materiais processados pelo Core: 110'},
        {'label': 'Materiais revisados humanamente: 95'},
        {'label': 'Materiais aprovados: 90'},
        {'label': 'Materiais certificados: 80'},
        {
          'label':
              'Taxa de conformidade: 66,7% '
              '(certificados sobre o total de materiais)',
        },
      ],
      'categoryState': 'ready',
      'categoryEmptyLabel': '',
      'categoryItems': <Map<String, Object>>[
        {
          'label':
              'Categoria Apostila: 70 materiais no total, '
              '65 processados, 60 revisados, 58 aprovados e '
              '50 certificados; taxa de aprovação de 82,9%.',
        },
        {
          'label':
              'Categoria Slide: 50 materiais no total, '
              '45 processados, 35 revisados, 32 aprovados e '
              '30 certificados; taxa de aprovação de 64,0%.',
        },
      ],
      'checklistItems': <Map<String, Object>>[
        {
          'heading': 'Art. 63, §1º',
          'label':
              'Conteúdo em formatos acessíveis (HTML, TXT, PDF/UA, '
              'MP3). Situação: Conforme. Evidência: 4 formatos '
              'disponíveis.',
        },
        {
          'heading': 'Art. 63, §3º',
          'label':
              'Revisão humana de materiais processados por IA. '
              'Situação: Conforme. Evidência: 95 materiais '
              'revisados.',
        },
        {
          'heading': 'Art. 68',
          'label':
              'QR Code para validação pública de certificados. '
              'Situação: Pendente. Evidência: Validação em '
              '/certificados/:hash.',
        },
      ],
      'downloadUrl': '/api/v1/reports/conformidade-lbi.html',
      'downloadFilename': 'conformidade-lbi.html',
    });
  }
  switch (variant) {
    case 'loading':
      data['state'] = 'loading';
    case 'error':
      data['state'] = 'error';
    case 'errorAnonymous':
      data['state'] = 'error';
      data['errorAction'] = 'login';
      data['errorMessage'] =
          'Você precisa entrar na sua conta para ver esta tela.';
    case 'empty':
      data['state'] = 'empty';
      data['items'] = const <Map<String, Object>>[];
      if (screenId == 'reviews') {
        data['queueState'] = 'empty';
        data['queueItems'] = const <Map<String, Object>>[];
        data['activeState'] = 'empty';
        data['activeItems'] = const <Map<String, Object>>[];
        data['canConcludeState'] = 'none';
        data['historyState'] = 'empty';
      }
    case 'listEmpty':
      data['listState'] = 'empty';
      data['items'] = const <Map<String, Object>>[];
  }
  return data;
}

Map<String, Object?> _payloadJson(RfwScreenPayload payload) =>
    <String, Object?>{
      'screenId': payload.screenId,
      'title': payload.title,
      'rfwtxt': payload.rfwtxt,
      'initialData': payload.initialData,
    };

/// Monta o documento completo das fixtures (determinístico).
Map<String, Object?> buildSduiFixtures() {
  final screens = <Map<String, Object?>>[];
  for (final screenId in sduiFixtureScreenIds) {
    final ready = ScreenBuilders.buildScreen(
      screenId,
      queryParams: _queryParams,
      data: _dataFor(screenId, 'ready'),
    );
    if (ready == null) {
      throw StateError('buildScreen retornou null para $screenId');
    }
    final variants = <String, Object?>{'ready': _payloadJson(ready)};
    // Variantes só existem se o rfwtxt realmente trata aquele estado.
    if (ready.rfwtxt.contains('"loading":')) {
      variants['loading'] = _payloadJson(
        ScreenBuilders.buildScreen(
          screenId,
          queryParams: _queryParams,
          data: _dataFor(screenId, 'loading'),
        )!,
      );
    }
    if (ready.rfwtxt.contains('"error":')) {
      variants['error'] = _payloadJson(
        ScreenBuilders.buildScreen(
          screenId,
          queryParams: _queryParams,
          data: _dataFor(screenId, 'error'),
        )!,
      );
      // Anônimo em tela protegida: errorAction=login, botão "Entrar".
      variants['errorAnonymous'] = _payloadJson(
        ScreenBuilders.buildScreen(
          screenId,
          queryParams: _queryParams,
          data: _dataFor(screenId, 'errorAnonymous'),
        )!,
      );
    }
    if (ready.rfwtxt.contains('"empty":') &&
        !ready.rfwtxt.contains('switch data.listState')) {
      variants['empty'] = _payloadJson(
        ScreenBuilders.buildScreen(
          screenId,
          queryParams: _queryParams,
          data: _dataFor(screenId, 'empty'),
        )!,
      );
    }
    if (ready.rfwtxt.contains('switch data.listState')) {
      variants['listEmpty'] = _payloadJson(
        ScreenBuilders.buildScreen(
          screenId,
          queryParams: _queryParams,
          data: _dataFor(screenId, 'listEmpty'),
        )!,
      );
    }
    screens.add(<String, Object?>{'screenId': screenId, 'variants': variants});
  }
  return <String, Object?>{
    'generatedBy':
        'server/test/sdui_fixture_data.dart (ScreenBuilders.buildScreen '
        'com dados representativos no formato de sdui_routes.dart)',
    'screens': screens,
  };
}

/// Regenera `app/test/fixtures/sdui_screens.json`.
/// Uso (a partir de `server/`): `dart test/sdui_fixture_data.dart`
void main(List<String> args) {
  final output = args.isNotEmpty
      ? args.first
      : '../app/test/fixtures/sdui_screens.json';
  final file = File(output);
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(buildSduiFixtures())}\n',
  );
  stdout.writeln('fixtures escritas em ${file.path}');
}
