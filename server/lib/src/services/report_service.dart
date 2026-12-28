import 'package:sqlite3/sqlite3.dart';

/// Report service for generating CSV and HTML compliance reports.
class ReportService {
  ReportService(this._db);

  final Database _db;

  // ──────────────────────────────────────────────────────────────
  // Audit Log CSV Export
  // ──────────────────────────────────────────────────────────────

  String generateAuditCsv({
    DateTime? from,
    DateTime? to,
    String? userId,
    String? action,
    String? resource,
    int limit = 10000,
  }) {
    final where = <String>[];
    final params = <Object?>[];
    if (from != null) {
      where.add('timestamp >= ?');
      params.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('timestamp <= ?');
      params.add(to.toIso8601String());
    }
    if (userId != null) {
      where.add('user_id = ?');
      params.add(int.tryParse(userId) ?? 0);
    }
    if (action != null) {
      where.add('action = ?');
      params.add(action);
    }
    if (resource != null) {
      where.add('resource = ?');
      params.add(resource);
    }
    params.add(limit);

    final rows = _db.select(
      'SELECT * FROM audit_logs ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} ORDER BY timestamp DESC LIMIT ?',
      params,
    );

    final headers = [
      'id',
      'timestamp',
      'user_id',
      'user_name',
      'user_email',
      'action',
      'resource',
      'resource_id',
      'ip_address',
      'details',
    ];

    final sb = StringBuffer();
    sb.writeln(headers.join(','));

    for (final row in rows) {
      final values = headers.map((h) {
        final v = row[h];
        if (v == null) return '';
        final str = v.toString();
        // Escape CSV
        if (str.contains(',') || str.contains('"') || str.contains('\n')) {
          return '"${str.replaceAll('"', '""')}"';
        }
        return str;
      }).join(',');
      sb.writeln(values);
    }

    return sb.toString();
  }

  // ──────────────────────────────────────────────────────────────
  // Materials CSV Export
  // ──────────────────────────────────────────────────────────────

  String generateMaterialsCsv({
    String? category,
    String? status,
    int? teacherId,
    int? classId,
    DateTime? from,
    DateTime? to,
    int limit = 10000,
  }) {
    final where = <String>[];
    final params = <Object?>[];
    if (category != null) {
      where.add('m.category = ?');
      params.add(category);
    }
    if (status != null) {
      where.add('m.current_status = ?');
      params.add(status);
    }
    if (teacherId != null) {
      where.add('m.teacher_user_id = ?');
      params.add(teacherId);
    }
    if (classId != null) {
      where.add('m.class_id = ?');
      params.add(classId);
    }
    if (from != null) {
      where.add('m.created_at >= ?');
      params.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('m.created_at <= ?');
      params.add(to.toIso8601String());
    }
    params.add(limit);

    final rows = _db.select(
      'SELECT m.*, u.name AS teacher_name, u.email AS teacher_email, c.code AS class_code, s.name AS subject_name '
      'FROM materials m '
      'LEFT JOIN users u ON u.id = m.teacher_user_id '
      'LEFT JOIN classes c ON c.id = m.class_id '
      'LEFT JOIN subjects s ON s.id = m.subject_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY m.created_at DESC LIMIT ?',
      params,
    );

    // Colunas reais de materials (current_status/teacher_user_id);
    // sem sha256/storage_path, que são da versão e caminho interno.
    final headers = [
      'id',
      'title',
      'description',
      'category',
      'current_status',
      'publish_at',
      'teacher_user_id',
      'teacher_name',
      'teacher_email',
      'class_id',
      'class_code',
      'subject_id',
      'subject_name',
      'created_at',
      'updated_at',
    ];

    final sb = StringBuffer();
    sb.writeln(headers.join(','));

    for (final row in rows) {
      final values = headers.map((h) {
        final v = row[h];
        if (v == null) return '';
        final str = v.toString();
        if (str.contains(',') || str.contains('"') || str.contains('\n')) {
          return '"${str.replaceAll('"', '""')}"';
        }
        return str;
      }).join(',');
      sb.writeln(values);
    }

    return sb.toString();
  }

  // ──────────────────────────────────────────────────────────────
  // LBI Compliance HTML Report
  // ──────────────────────────────────────────────────────────────

  String generateLbiComplianceHtml({
    DateTime? periodStart,
    DateTime? periodEnd,
    int? institutionId,
  }) {
    final institutionName = institutionId != null
        ? (_db.select('SELECT name FROM institutions WHERE id = ?', [institutionId]).firstOrNull?['name'] as String? ?? 'Todas as Instituições')
        : 'Todas as Instituições';

    final stats = _computeLbiStats(periodStart, periodEnd, institutionId);
    final totalMaterials = stats['totalMaterials'] as int;
    final processedMaterials = stats['processedMaterials'] as int;
    final reviewedMaterials = stats['reviewedMaterials'] as int;
    final approvedMaterials = stats['approvedMaterials'] as int;
    final certifiedMaterials = stats['certifiedMaterials'] as int;
    final complianceRate = stats['complianceRate'] as double;
    final byCategory = stats['byCategory'] as List<Map<String, Object?>>;

    final now = DateTime.now();
    final generatedAt = now.toIso8601String().split('T')[0];

    return '''
<!DOCTYPE html>
<html lang="pt-BR">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Relatório de Conformidade LBI - $institutionName</title>
  <style>
    ${_lbiCss()}
  </style>
</head>
<body>
  <div class="page">
    <header class="report-header">
      <div class="logo-section">
        <h1>Acessília</h1>
        <p class="subtitle">Sistema de Acessibilidade Digital</p>
      </div>
      <div class="report-title-section">
        <h2>Relatório de Conformidade LBI</h2>
        <p class="institution">$institutionName</p>
        <p class="period">
          Período: ${_formatPeriod(periodStart, periodEnd)}
        </p>
        <p class="generated">Gerado em: $generatedAt</p>
      </div>
    </header>

    <section class="executive-summary">
      <h3>Sumário Executivo</h3>
      <div class="metrics-grid">
        <div class="metric-card">
          <span class="metric-value">$totalMaterials</span>
          <span class="metric-label">Total de Materiais</span>
        </div>
        <div class="metric-card">
          <span class="metric-value">$processedMaterials</span>
          <span class="metric-label">Processados pelo Core</span>
        </div>
        <div class="metric-card">
          <span class="metric-value">$reviewedMaterials</span>
          <span class="metric-label">Revisados Humanamente</span>
        </div>
        <div class="metric-card">
          <span class="metric-value">$approvedMaterials</span>
          <span class="metric-label">Aprovados</span>
        </div>
        <div class="metric-card">
          <span class="metric-value">$certifiedMaterials</span>
          <span class="metric-label">Certificados</span>
        </div>
        <div class="metric-card">
          <span class="metric-value">${complianceRate.toStringAsFixed(1)}%</span>
          <span class="metric-label">Taxa de Conformidade</span>
        </div>
      </div>
    </section>

    <section class="detailed-metrics">
      <h3>Métricas Detalhadas por Categoria</h3>
      <table class="metrics-table">
        <thead>
          <tr>
            <th>Categoria</th>
            <th>Total</th>
            <th>Processados</th>
            <th>Revisados</th>
            <th>Aprovados</th>
            <th>Certificados</th>
            <th>Taxa Aprovação</th>
          </tr>
        </thead>
        <tbody>
          ${byCategory.map((cat) => '''
          <tr>
            <td>${cat['category'] as String}</td>
            <td>${cat['total'] as int}</td>
            <td>${cat['processed'] as int}</td>
            <td>${cat['reviewed'] as int}</td>
            <td>${cat['approved'] as int}</td>
            <td>${cat['certified'] as int}</td>
            <td>${(cat['approvalRate'] as double).toStringAsFixed(1)}%</td>
          </tr>''').join('')}
        </tbody>
      </table>
    </section>

    <section class="requirements-checklist">
      <h3>Checklist de Requisitos LBI (Lei Brasileira de Inclusão)</h3>
      <table class="checklist-table">
        <thead>
          <tr>
            <th>Requisito</th>
            <th>Descrição</th>
            <th>Status</th>
            <th>Evidência</th>
          </tr>
        </thead>
        <tbody>
          ${_lbiChecklist(stats).map((item) => '''
          <tr>
            <td>${item['requirement']}</td>
            <td>${item['description']}</td>
            <td class="${item['compliant'] == true ? 'status-ok' : 'status-pending'}">
              ${item['compliant'] == true ? '✓ Conforme' : '✗ Pendente'}
            </td>
            <td>${item['evidence']}</td>
          </tr>''').join('')}
        </tbody>
      </table>
    </section>

    <section class="signatures">
      <h3>Assinaturas</h3>
      <div class="signature-grid">
        <div class="signature-block">
          <div class="signature-line"></div>
          <p class="signature-name">Responsável pela Acessibilidade</p>
          <p class="signature-title">Coordenador de Acessibilidade Digital</p>
          <p class="signature-date">Data: ____/____/________</p>
        </div>
        <div class="signature-block">
          <div class="signature-line"></div>
          <p class="signature-name">Diretor(a) da Instituição</p>
          <p class="signature-title">Reitor(a) / Diretor(a) Geral</p>
          <p class="signature-date">Data: ____/____/________</p>
        </div>
      </div>
    </section>

    <footer class="report-footer">
      <p>Este relatório foi gerado automaticamente pelo Sistema Acessília.</p>
      <p>Para validação, acesse: <a href="/relatorios/conformidade-lbi.html">versão online</a></p>
      <p class="hash">Hash do relatório: ${_generateReportHash(stats)}</p>
    </footer>
  </div>
</body>
</html>
''';
  }

  /// Relatório LBI estruturado (etapa 13): os mesmos números e o
  /// mesmo checklist do HTML, para a tela SDUI `admin_lbi_report`
  /// renderizar sem raspar o relatório. Status nunca é só cor:
  /// cada item traz `compliant` e a evidência em texto.
  Map<String, Object?> lbiReportData({
    DateTime? periodStart,
    DateTime? periodEnd,
    int? institutionId,
  }) {
    final institutionName = institutionId != null
        ? (_db.select('SELECT name FROM institutions WHERE id = ?', [
                institutionId,
              ]).firstOrNull?['name']
              as String? ??
              'Todas as Instituições')
        : 'Todas as Instituições';
    final stats = _computeLbiStats(periodStart, periodEnd, institutionId);
    return <String, Object?>{
      'institutionName': institutionName,
      'periodLabel': _formatPeriod(periodStart, periodEnd),
      ...stats,
      'checklist': _lbiChecklist(stats),
    };
  }

  /// Checklist LBI compartilhado entre o HTML e a tela: uma só
  /// definição de requisito/evidência, para os dois nunca
  /// divergirem sobre o que está conforme.
  List<Map<String, Object?>> _lbiChecklist(Map<String, Object?> stats) {
    final reviewedMaterials = stats['reviewedMaterials'] as int;
    final certifiedMaterials = stats['certifiedMaterials'] as int;
    return <Map<String, Object?>>[
      {
        'requirement': 'Art. 63, §1º',
        'description':
            'Conteúdo em formatos acessíveis (HTML, TXT, PDF/UA, MP3)',
        'compliant': stats['hasAccessibleFormats'],
        'evidence':
            '${stats['accessibleFormatsCount']} formatos disponíveis',
      },
      {
        'requirement': 'Art. 63, §2º',
        'description': 'TTS (Text-to-Speech) em português brasileiro',
        'compliant': stats['hasTts'],
        'evidence': '${stats['ttsEngines']} motores disponíveis',
      },
      {
        'requirement': 'Art. 63, §3º',
        'description': 'Revisão humana de materiais processados por IA',
        'compliant': stats['hasHumanReview'],
        'evidence': '$reviewedMaterials materiais revisados',
      },
      {
        'requirement': 'Art. 67',
        'description': 'Certificado de conformidade com hash SHA-256',
        'compliant': stats['hasCertificates'],
        'evidence': '$certifiedMaterials certificados emitidos',
      },
      {
        'requirement': 'Art. 68',
        'description': 'QR Code para validação pública de certificados',
        'compliant': stats['hasQrCodes'],
        'evidence': 'Validação em /certificados/:hash',
      },
      {
        'requirement': 'WCAG 2.2',
        'description': 'Contraste, navegação por teclado, semântica ARIA',
        'compliant': true,
        'evidence': 'Implementado no frontend Flutter',
      },
    ];
  }

  Map<String, Object?> _computeLbiStats(DateTime? from, DateTime? to, int? institutionId) {
    final where = <String>[];
    final params = <Object?>[];
    if (from != null) {
      where.add('m.created_at >= ?');
      params.add(from.toIso8601String());
    }
    if (to != null) {
      where.add('m.created_at <= ?');
      params.add(to.toIso8601String());
    }
    if (institutionId != null) {
      // Join through classes -> courses -> departments -> campuses -> institutions
      where.add('EXISTS (SELECT 1 FROM classes cl JOIN courses co ON co.id = cl.course_id JOIN departments d ON d.id = co.department_id JOIN campuses ca ON ca.id = d.campus_id WHERE ca.institution_id = ? AND cl.id = m.class_id)');
      params.add(institutionId);
    }

    final whereClause = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';

    // Total materials
    final totalMaterials = _db.select(
      'SELECT COUNT(*) AS total FROM materials m $whereClause',
      params,
    ).first['total'] as int;

    // Processed materials (have version type PROCESSADO_BOT)
    final processedMaterials = _db.select(
      'SELECT COUNT(DISTINCT m.id) AS total FROM materials m JOIN material_versions mv ON mv.material_id = m.id WHERE mv.version_type = \'PROCESSADO_BOT\' $whereClause',
      params,
    ).first['total'] as int;

    // Reviewed materials (have review with status != PENDENTE)
    final reviewedMaterials = _db.select(
      'SELECT COUNT(DISTINCT m.id) AS total FROM materials m JOIN reviews r ON r.material_version_id IN (SELECT id FROM material_versions WHERE material_id = m.id) WHERE r.status != \'PENDENTE\' $whereClause',
      params,
    ).first['total'] as int;

    // Approved materials
    final approvedMaterials = _db.select(
      'SELECT COUNT(DISTINCT m.id) AS total FROM materials m JOIN reviews r ON r.material_version_id IN (SELECT id FROM material_versions WHERE material_id = m.id) WHERE r.status = \'APROVADO\' $whereClause',
      params,
    ).first['total'] as int;

    // Certified materials
    final certifiedMaterials = _db.select(
      'SELECT COUNT(DISTINCT c.material_id) AS total FROM certificates c JOIN materials m ON m.id = c.material_id WHERE c.status IN (\'VALIDO\', \'EMITIDO\') $whereClause',
      params,
    ).first['total'] as int;

    // By category
    final categoryRows = _db.select(
      'SELECT m.category, COUNT(*) AS total FROM materials m $whereClause GROUP BY m.category ORDER BY total DESC',
      params,
    );

    final byCategory = categoryRows.map((row) {
      final cat = row['category'] as String;
      final catWhere = [...where, 'm.category = ?'];
      final catParams = [...params, cat];

      final catTotal = _db.select(
        'SELECT COUNT(*) AS total FROM materials m ${catWhere.isEmpty ? '' : 'WHERE ${catWhere.join(' AND ')}'}',
        catParams,
      ).first['total'] as int;

      final catProcessed = _db.select(
        'SELECT COUNT(DISTINCT m.id) AS total FROM materials m JOIN material_versions mv ON mv.material_id = m.id WHERE mv.version_type = \'PROCESSADO_BOT\' ${catWhere.isEmpty ? '' : 'AND ${catWhere.join(' AND ')}'}',
        catParams,
      ).first['total'] as int;

      final catReviewed = _db.select(
        'SELECT COUNT(DISTINCT m.id) AS total FROM materials m JOIN reviews r ON r.material_version_id IN (SELECT id FROM material_versions WHERE material_id = m.id) WHERE r.status != \'PENDENTE\' ${catWhere.isEmpty ? '' : 'AND ${catWhere.join(' AND ')}'}',
        catParams,
      ).first['total'] as int;

      final catApproved = _db.select(
        'SELECT COUNT(DISTINCT m.id) AS total FROM materials m JOIN reviews r ON r.material_version_id IN (SELECT id FROM material_versions WHERE material_id = m.id) WHERE r.status = \'APROVADO\' ${catWhere.isEmpty ? '' : 'AND ${catWhere.join(' AND ')}'}',
        catParams,
      ).first['total'] as int;

      final catCertified = _db.select(
        'SELECT COUNT(DISTINCT c.material_id) AS total FROM certificates c JOIN materials m ON m.id = c.material_id WHERE c.status IN (\'VALIDO\', \'EMITIDO\') ${catWhere.isEmpty ? '' : 'AND ${catWhere.join(' AND ')}'}',
        catParams,
      ).first['total'] as int;

      return {
        'category': cat,
        'total': catTotal,
        'processed': catProcessed,
        'reviewed': catReviewed,
        'approved': catApproved,
        'certified': catCertified,
        'approvalRate': catTotal > 0 ? (catApproved / catTotal * 100) : 0.0,
      };
    }).toList();

    // Compliance checks
    final hasAccessibleFormats = _db.select(
      "SELECT 1 FROM materials m JOIN material_versions mv ON mv.material_id = m.id WHERE mv.version_type IN ('HTML', 'TXT', 'PDF_UA', 'MP3') LIMIT 1",
    ).isNotEmpty;

    final accessibleFormatsCount = _db.select(
      "SELECT COUNT(DISTINCT mv.version_type) AS total FROM material_versions mv WHERE mv.version_type IN ('HTML', 'TXT', 'PDF_UA', 'MP3')",
    ).first['total'] as int;

    final hasTts = _db.select(
      "SELECT 1 FROM materials m JOIN material_versions mv ON mv.material_id = m.id WHERE mv.version_type = 'MP3' LIMIT 1",
    ).isNotEmpty;

    final ttsEngines = 2; // Piper + edge-tts

    final hasHumanReview = reviewedMaterials > 0;
    final hasCertificates = certifiedMaterials > 0;
    final hasQrCodes = _db.select("SELECT 1 FROM certificates WHERE qr_code_url IS NOT NULL LIMIT 1").isNotEmpty;

    final complianceRate = totalMaterials > 0 ? (certifiedMaterials / totalMaterials * 100) : 0.0;

    return {
      'totalMaterials': totalMaterials,
      'processedMaterials': processedMaterials,
      'reviewedMaterials': reviewedMaterials,
      'approvedMaterials': approvedMaterials,
      'certifiedMaterials': certifiedMaterials,
      'complianceRate': complianceRate,
      'byCategory': byCategory,
      'hasAccessibleFormats': hasAccessibleFormats,
      'accessibleFormatsCount': accessibleFormatsCount,
      'hasTts': hasTts,
      'ttsEngines': ttsEngines,
      'hasHumanReview': hasHumanReview,
      'hasCertificates': hasCertificates,
      'hasQrCodes': hasQrCodes,
    };
  }

  String _formatPeriod(DateTime? start, DateTime? end) {
    if (start == null && end == null) return 'Todo o período';
    if (start != null && end != null) {
      return '${_formatDate(start)} a ${_formatDate(end)}';
    }
    if (start != null) return 'Desde ${_formatDate(start)}';
    return 'Até ${_formatDate(end!)}';
  }

  String _formatDate(DateTime dt) {
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
  }

  String _generateReportHash(Map<String, Object?> stats) {
    final str = stats.toString();
    // Simple hash for display
    int hash = 0;
    for (final codeUnit in str.codeUnits) {
      hash = (hash * 31 + codeUnit) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0').toUpperCase();
  }

  String _lbiCss() {
    return '''
    * { box-sizing: border-box; margin: 0; padding: 0; }
    body { font-family: 'DejaVu Sans', 'Helvetica Neue', Arial, sans-serif; line-height: 1.5; color: #1a1a1a; background: #fff; font-size: 11pt; }
    .page { max-width: 210mm; margin: 0 auto; padding: 20mm; background: white; }

    .report-header {
      display: flex; justify-content: space-between; align-items: flex-start;
      border-bottom: 3px solid #2c3e50; padding-bottom: 1rem; margin-bottom: 2rem;
    }
    .logo-section h1 { font-size: 24pt; color: #2c3e50; margin: 0; }
    .subtitle { color: #666; font-size: 10pt; margin: 0; }
    .report-title-section { text-align: right; }
    .report-title-section h2 { font-size: 18pt; color: #2c3e50; margin: 0 0 0.5rem; }
    .institution { font-size: 12pt; color: #444; margin: 0; }
    .period { font-size: 10pt; color: #666; margin: 0.25rem 0; }
    .generated { font-size: 9pt; color: #999; margin: 0; }

    section { margin-bottom: 2rem; }
    h3 { font-size: 14pt; color: #2c3e50; border-bottom: 2px solid #3498db; padding-bottom: 0.5rem; margin-bottom: 1rem; }

    .metrics-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: 1rem; }
    .metric-card {
      background: #f8f9fa; border: 1px solid #dee2e6; border-radius: 8px;
      padding: 1rem; text-align: center;
    }
    .metric-value { display: block; font-size: 24pt; font-weight: 700; color: #2c3e50; line-height: 1; }
    .metric-label { display: block; font-size: 9pt; color: #666; margin-top: 0.25rem; text-transform: uppercase; letter-spacing: 0.5px; }

    table { width: 100%; border-collapse: collapse; font-size: 9pt; }
    th, td { padding: 0.5rem; text-align: left; border: 1px solid #dee2e6; }
    th { background: #2c3e50; color: white; font-weight: 600; }
    tr:nth-child(even) { background: #f8f9fa; }

    .status-ok { color: #27ae60; font-weight: 600; }
    .status-pending { color: #e74c3c; font-weight: 600; }

    .signatures { margin-top: 3rem; }
    .signature-grid { display: grid; grid-template-columns: repeat(2, 1fr); gap: 3rem; margin-top: 2rem; }
    .signature-block { text-align: center; }
    .signature-line { border-bottom: 1px solid #333; height: 40px; margin-bottom: 0.5rem; }
    .signature-name { font-weight: 600; margin: 0; }
    .signature-title { font-size: 9pt; color: #666; margin: 0; }
    .signature-date { font-size: 9pt; color: #999; margin: 0.5rem 0 0; }

    .report-footer {
      margin-top: 3rem; padding-top: 1rem; border-top: 1px solid #dee2e6;
      text-align: center; font-size: 9pt; color: #999;
    }
    .report-footer a { color: #3498db; }
    .hash { font-family: monospace; font-size: 8pt; margin-top: 0.5rem; }

    @media print {
      .page { padding: 0; max-width: none; }
      .no-print { display: none; }
      @page { margin: 15mm; size: A4; }
      body { font-size: 10pt; }
    }
    ''';
  }

  // ──────────────────────────────────────────────────────────────
  // Generate all reports
  // ──────────────────────────────────────────────────────────────

  Map<String, String> generateAllReports({
    DateTime? periodStart,
    DateTime? periodEnd,
    int? institutionId,
  }) {
    return {
      'audit.csv': generateAuditCsv(from: periodStart, to: periodEnd),
      'materials.csv': generateMaterialsCsv(from: periodStart, to: periodEnd),
      'conformidade-lbi.html': generateLbiComplianceHtml(
        periodStart: periodStart,
        periodEnd: periodEnd,
        institutionId: institutionId,
      ),
    };
  }
}