# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

**Acessilia Flutter** — Server-Driven UI (SDUI) application using Remote Flutter Widgets (RFW) with a Dart Shelf backend. The architecture follows Document-Driven Design (DDR) with 100% SDUI on the client — zero native Flutter screens, all UI loaded from `.rfwtxt` templates served by the backend.

```
acessilia-flutter/
├── server/   # Dart Shelf server (acessilia_sdui_server) — 58 endpoints, RFW templates, JSON persistence
├── app/      # Flutter client (acessilia_app) — RFW runtime, offline cache, accessibility widgets
└── docs/     # Complete documentation (architecture, API, guides)
```

## Common Commands

### Server (Dart Shelf)
```bash
cd server
dart pub get                    # Install dependencies
dart run bin/server.dart        # Run server (default: http://0.0.0.0:8081)
dart run bin/server.dart -p 8081  # Custom port
dart test                       # Run all tests (16 tests)
dart analyze                    # Static analysis
```

### Client (Flutter)
```bash
cd app
flutter pub get                 # Install dependencies
flutter run                     # Run app (connects to localhost:8080 by default)
flutter run --dart-define=SDUI_BASE_URL=http://192.168.1.100:8081  # Custom server URL
flutter analyze                 # Static analysis
flutter test                    # Run all tests
flutter test test/rfw_repository_test.dart  # Run single test file
flutter build apk --release --dart-define=SDUI_BASE_URL=https://www.acessilia3.inf.ufg.br/app  # Production build
```

### Full Test Suite
```bash
# Server tests
cd server && dart test

# Client tests
cd app && flutter test
```

## Architecture Highlights

### SDUI Data Flow
```
Flutter App (RfwScreenPage)
    → RfwRepository.fetchScreen("screenId")
        → GET /api/v1/screens/<screenId> (Dart Shelf)
            → ScreenBuilders.buildScreen() returns RfwScreenPayload {screenId, title, rfwtxt, initialData}
        → Parse .rfwtxt → Runtime.update() → RemoteWidget renders
    → Cache: 200 responses saved to SharedPreferences (key: rfw_cache_<screenId>)
    → Offline: Falls back to cache → embedded offline template for "home"
```

### RFW Libraries Registered (in `app/lib/src/rfw/acessilia_local_widgets.dart`)
| Library | Source | Widgets |
|---------|--------|---------|
| `core.widgets` | `createCoreWidgets()` | Column, Row, Padding, Center, SizedBox, ListView, Text, Container, etc. |
| `core.material` | `createMaterialWidgets()` | ElevatedButton, OutlinedButton, Card, AppBar, Switch, Chip, etc. |
| `acessilia.accessibility` | `createAcessiliaAccessibilityWidgets()` | `AccessibleSemantics`, `SemanticHeader`, `AccessibleCard` |
| `acessilia.forms` | `createAcessiliaFormWidgets()` | `AccessibleTextField`, `AccessibleSwitchTile` |

### Supported Client Events (`onEvent` in `rfw_screen_page.dart`)
| Event | Arguments | Behavior |
|-------|-----------|----------|
| `navigate` | `screenId` + query params | `Navigator.push` to new `RfwScreenPage` |
| `back` | `{}` | `Navigator.pop()` |
| `refresh` | `{}` | Reload current screen from server |
| `fieldChanged` | `key`, `value` | Updates `_formValues[key]` + `_data.update('form', ...)` |
| `submit` | `endpoint` (default `/api/v1/actions/submit`) | POST `_formValues` to allowed endpoints only |

### Server Endpoints (58 total, in `server/lib/src/routes/sdui_routes.dart`)
Key categories:
- **SDUI/RFW**: `GET /api/v1/screens/<screenId>` (30+ screens: home, dashboard, materials, courses, admin_*, etc.)
- **Auth**: `POST /api/v1/actions/login`, `POST /api/v1/auth/login`, `GET /api/v1/auth/me`
- **Preferences**: `GET/POST /api/v1/usuarios/preferencias`
- **Materials**: `GET /api/v1/materials`, `GET /<id>/tts/chunks`, `GET /<id>/download`
- **Academic**: Courses, Subjects, Classes, Enrollments
- **Admin**: Institutions, Campuses, Departments, Academic Periods, Roles, Permissions, Users, Audit Logs, Backups, System Config
- **SSE**: `GET /api/v1/notifications/stream` (30s heartbeat)
- **Webhook**: `POST /api/v1/webhooks/bot-acess` (idempotent job completion)
- **Health**: `GET /health`, `GET /healthz`

### Persistence (`server/lib/src/data/database.dart`)
- SQLite (WAL, FK) at `data/database.sqlite` (configurable via `DATABASE_PATH` env)
- Migrations in `server/migrations/*.sql`, applied transactionally with SHA-256 checksums tracked in `schema_migrations` (etapa 9); never edit an applied migration
- Repositories in `server/lib/src/data/repositories/`; the legacy JSON store was removed in etapa 9
- Uploads in `uploads/` (configurable via `SDUI_UPLOAD_DIR`); scheduled backup of DB+uploads in `deploy/backup.sh`

### Server Environment Variables
| Variable | Default | Description |
|----------|---------|-------------|
| `PORT` | `8081` | HTTP port |
| `DATABASE_PATH` | `data/database.sqlite` | SQLite database file |
| `MIGRATIONS_DIR` | `migrations` | SQL migrations directory |
| `SDUI_UPLOAD_DIR` | `uploads` | Uploaded/processed files directory |
| `SDUI_BIND_ADDRESS` | `0.0.0.0` | Bind address |
| `SDUI_ALLOWED_ORIGINS` | `*` | CORS origins (comma-separated) |
| `SDUI_WEBHOOK_TOKEN` | — | Bearer token for bot-acess webhook (required: webhook is fail-closed without it) |

### Client Environment (via `--dart-define`)
| Variable | Default (Dev) | Production |
|----------|---------------|------------|
| `SDUI_BASE_URL` | `http://10.0.2.2:8080` (Android), `http://localhost:8080` | `https://www.acessilia3.inf.ufg.br/app` |

## Key Files to Know

| File | Purpose |
|------|---------|
| `server/bin/server.dart` | Entry point: port resolution, CORS, error handler, shelf_io.serve |
| `server/lib/src/routes/sdui_routes.dart` | `createSduiRouter()` — all 58 routes + middleware pipeline |
| `server/lib/src/screens/screen_builders.dart` | `ScreenBuilders.buildScreen()` — 30+ `.rfwtxt` templates |
| `server/lib/src/data/database.dart` | `AcessiliaDatabase` — SQLite, transactional migrations with checksum |
| `app/lib/main.dart` | `AcessiliaApp` — MaterialApp + high contrast theme toggle |
| `app/lib/src/data/rfw_repository.dart` | `RfwRepository` — HTTP fetch, SharedPreferences cache, offline fallback |
| `app/lib/src/presentation/rfw_screen_page.dart` | `RfwScreenPage` — Runtime, DynamicContent, RemoteWidget, event handler |
| `app/lib/src/rfw/acessilia_local_widgets.dart` | Local widget libraries for accessibility + forms |
| `app/lib/src/data/api_service.dart` | `ApiService` — Core API client (Fastify backend) |

## Testing Patterns

### Server Tests (`server/test/sdui_routes_test.dart`)
```dart
final database = AcessiliaDatabase.inMemory();
final handler = createSduiRouter(database: database, sessionManager: sessions).call;
final response = await handler(Request('GET', Uri.parse('http://localhost/api/v1/screens/home')));
expect(response.statusCode, 200);
```

### Client Tests (`app/test/`)
- `rfw_repository_test.dart`: Unit tests with `MockClient` for HTTP
- `widget_test.dart`: Integration tests with `WidgetTester`, `SharedPreferences.setMockInitialValues`

## Accessibility Features (WCAG 2.2 AAA by Design)
- `Semantics` on all custom widgets (`AccessibleSemantics`, `SemanticHeader`, `AccessibleCard`)
- High contrast theme: `ColorScheme.highContrastLight` toggled via `fieldChanged` with `key: "highContrast"`
- Font size slider (12–28px), dyslexia font toggle, reading ruler
- `AccessibleTextField` supports `obscureText` for passwords
- All endpoints return `Content-Type: application/json; charset=utf-8`, `Cache-Control: no-cache`

## Security Notes
- Argon2id password hashing (stored as `passwordHash` in JSON)
- CSRF token `_csrf` required for browser mutations
- Rate limiting on `/login`, `/auth/*`
- IDOR prevention: scope checks per class/enrollment + `hasPermission()` on every route
- Last admin protection: cannot remove final administrator
- CORS: `SDUI_ALLOWED_ORIGINS` with `Vary: Origin`
- Webhook Bearer token via `SDUI_WEBHOOK_TOKEN` (fail-closed when unset); API routes use the user session

## Documentation References
- `docs/architecture/ARCHITECTURE.md` — Full architecture with Mermaid diagrams
- `docs/api/API_DART.md` — Complete endpoint reference (58 routes)
- `docs/api/sdui-contract.md` — RFW payload format, local libraries, events
- `docs/guides/flutter-engine.md` — Client implementation details
- `docs/README.md` — Quickstart and index