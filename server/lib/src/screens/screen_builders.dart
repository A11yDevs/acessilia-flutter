part 'screen_builders_core.dart';
part 'screen_builders_home.dart';
part 'screen_builders_materials.dart';
part 'screen_builders_account.dart';
part 'screen_builders_academic.dart';
part 'screen_builders_reviews.dart';
part 'screen_builders_admin.dart';
part 'screen_builders_admin_forms.dart';
part 'screen_builders_code_reader.dart';

/// Represents an RFW screen payload served by the backend.
class RfwScreenPayload {
  const RfwScreenPayload({
    required this.screenId,
    required this.title,
    required this.rfwtxt,
    this.initialData = const <String, Object>{},
  });

  final String screenId;
  final String title;
  final String rfwtxt;
  final Map<String, Object> initialData;

  Map<String, Object?> toJson() => <String, Object?>{
    'screenId': screenId,
    'title': title,
    'rfwtxt': rfwtxt,
    'initialData': initialData,
  };
}

/// Builds Remote Flutter Widgets (.rfwtxt) screen payloads.
///
/// Every [RfwScreenPayload.rfwtxt] is a valid RFW text library: it only
/// uses widget constructors, `data.*` references, `switch`, list loops
/// (`[...for item in data.items: ...]`) and `event "..." { ... }`
/// handlers, so the client's `parseLibraryFile` accepts it. There is no
/// Dart code (no async builders, HTTP calls or closures) in templates:
/// the server resolves all data up front and ships it in
/// [RfwScreenPayload.initialData], which the client loads into its
/// DynamicContent.
///
/// Data contract shared by the data-driven screens:
/// * `state`: `"ready"`, `"empty"`, `"error"` or `"loading"` — selects
///   which top-level widget the root `switch` renders. The route layer
///   (see `sdui_routes.dart`) injects the real state and items; the
///   defaults declared here keep every screen renderable on its own.
/// * `errorMessage`: human-readable message shown in the error state.
/// * `items`: list of display-ready maps (all values are strings,
///   numbers or booleans; ids are strings) rendered with a list loop.
/// * `form`: initial form values; the client seeds its form state from
///   it and reports edits through `fieldChanged` events.
/// * Botões de submit/TTS/download são `AccessibleButton` com
///   `isLoading: data.isSubmitting` (ou `isGeneratingAudio`/
///   `isDownloading`) E `busyKey` igual no botão e no evento
///   (endpoint/URL daquele botão): o cliente injeta o estado por
///   tipo nos dados e a chave em andamento no escopo, então só o
///   botão apertado anuncia "carregando, aguarde" desabilitado
///   focável — os outros do mesmo tipo aguardam, sem spinner.
///   Valores fechados (função, status, UF, formato, instituição,
///   campus) são seletores (`AccessibleSelectField`/
///   `AccessibleMultiSelectField`) com `options` {value, label}
///   nos dados — nunca texto livre para digitar de memória.
/// * Per-item action labels (`openLabel`, `listenLabel`, `viewLabel`,
///   `editLabel`, `enrollmentsLabel`, `downloadLabel`, `removeLabel`)
///   are composed by the route layer with the item's name/title
///   ("Abrir" seguido do título), so repeated buttons are distinct in the
///   screen reader's button list. The item title then appears ONLY
///   in its button, never also as a card heading/text, so it is not
///   read twice.
/// * Long lists (up to 200 items): on materials, the review queue
///   (plus review history), notifications and processing jobs
///   each item title is a level-3 heading (`headingLevel: 3` on the
///   item button/tile, or a `SemanticHeader` level 3), under the
///   section H2, so screen-reader heading navigation jumps item to
///   item. The title still appears once: the heading IS the item
///   button/tile title, never an extra copy of it. There is no
///   search or pagination yet — that needs a server query contract
///   (filter/page params in `screenData()` plus a search field in
///   the template) per screen; heading navigation plus the item
///   count announced on load are the current mitigation. Reviews in
///   progress are the exception: their conclude buttons already name
///   the material, so a title heading would read it twice.
/// * `tts_player`: `materialBlocks` carries the processed content as
///   structured blocks (`{kind, text, level?, ordered?, listIndex?,
///   listDepth?}` — paragraph/heading/listItem/blockquote/
///   preformatted) composed by the route layer from the processed
///   HTML, headings re-levelled under the H2 material title and a
///   leading title repeat already dropped. The screen renders them
///   with `AccessibleLongText` (one selectable semantics node per
///   paragraph, headings navigable); `materialText` stays the flat
///   string the TTS button speaks, unchanged.
class ScreenBuilders {
  static RfwScreenPayload? buildScreen(
    String screenId, {
    Map<String, String> queryParams = const <String, String>{},
    Map<String, Object> data = const <String, Object>{},
  }) {
    switch (screenId) {
      case 'home':
        return _buildHomeScreen(data);
      case 'dashboard':
        return _buildDashboardScreen(queryParams, data);
      case 'preferences':
        return _buildPreferencesScreen(queryParams, data);
      case 'materials':
        return _buildMaterialsScreen(data);
      case 'material_detail':
        return _buildMaterialDetailScreen(queryParams, data);
      case 'tts_player':
        return _buildTtsPlayerScreen(queryParams, data);
      case 'login':
        return _buildLoginScreen();
      case 'details':
        return _buildDetailsScreen(queryParams);
      case 'form':
        return _buildFormScreen();
      case 'courses':
        return _buildCoursesScreen(data);
      case 'course_detail':
        return _buildCourseDetailScreen(queryParams, data);
      case 'classes':
        return _buildClassesScreen(queryParams, data);
      case 'enrollments':
        return _buildEnrollmentsScreen(queryParams, data);
      case 'reviews':
        return _buildReviewsScreen(data);
      case 'review_compare':
        return _buildReviewCompareScreen(queryParams, data);
      case 'certificates':
        return _buildCertificatesScreen(data);
      case 'certificate_detail':
        return _buildCertificateDetailScreen(queryParams, data);
      case 'accessibility_requests':
        return _buildAccessibilityRequestsScreen(queryParams, data);
      case 'notifications':
        return _buildNotificationsScreen(data);
      case 'subjects':
        return _buildSubjectsScreen(data);
      case 'forbidden':
        return _buildForbiddenScreen(data);
      case 'not_found':
        return _buildNotFoundScreen(data);
      case 'admin_institutions':
        return _buildAdminInstitutionsScreen(data);
      case 'admin_institutions_form':
        return _buildAdminInstitutionFormScreen(queryParams, data);
      case 'admin_campuses':
        return _buildAdminCampusesScreen(queryParams, data);
      case 'admin_campuses_form':
        return _buildAdminCampusFormScreen(queryParams, data);
      case 'admin_departments':
        return _buildAdminDepartmentsScreen(queryParams, data);
      case 'admin_departments_form':
        return _buildAdminDepartmentFormScreen(queryParams, data);
      case 'admin_academic_periods':
        return _buildAdminAcademicPeriodsScreen(queryParams, data);
      case 'admin_academic_periods_form':
        return _buildAdminAcademicPeriodFormScreen(queryParams, data);
      case 'admin_roles':
        return _buildAdminRolesScreen(data);
      case 'admin_roles_form':
        return _buildAdminRoleFormScreen(queryParams, data);
      case 'admin_permissions':
        return _buildAdminPermissionsScreen(queryParams, data);
      case 'admin_users':
        return _buildAdminUsersScreen(data);
      case 'admin_users_form':
        return _buildAdminUserFormScreen(queryParams, data);
      case 'admin_user_roles':
        return _buildAdminUserRolesScreen(queryParams, data);
      case 'admin_audit_logs':
        return _buildAdminAuditLogsScreen(queryParams, data);
      case 'admin_processing_jobs':
        return _buildAdminProcessingJobsScreen(data);
      case 'admin_backups':
        return _buildAdminBackupsScreen(data);
      case 'admin_system_config':
        return _buildAdminSystemConfigScreen(data);
      case 'admin_lbi_report':
        return _buildAdminLbiReportScreen(data);
      case 'code_reader':
        return _buildCodeReaderScreen(queryParams);
      default:
        return null;
    }
  }

  /// Merges route-injected [data] over a screen's [defaults].
  ///
  /// The nested `form` map is merged key by key so the route layer can
  /// override individual field values without dropping the others.
}
