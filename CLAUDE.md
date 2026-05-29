# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

忆笙智云 (YsCode AI Cloud) open-source edition — an enterprise AI low-code platform. Two subprojects live side by side:

- `ys-boot-open/` — Spring Boot 3.3.3 / Java 21 backend
- `ys-vue-open/` — Vue 3.4 / TypeScript 5.4 frontend

## Commands

### Backend (`ys-boot-open/`)

```bash
# Build (skip tests)
mvn clean package -DskipTests

# Run dev server (entry point is ys-starter)
mvn spring-boot:run -pl ys-starter

# Run a single test class
mvn test -pl <module> -Dtest=MyTestClass

# Access points (after startup)
# API docs:    http://localhost:8910/yscode-open/doc.html
# Druid:       http://localhost:8910/yscode-open/druid/  (admin/admin)
```

### Frontend (`ys-vue-open/`)

```bash
npm install
npm run dev          # http://localhost:8888
npm run build
npm run lint-fix     # ESLint auto-fix
npm test             # vitest (watch)
npm run test:run     # vitest (single run)
```

## Backend Architecture

Four Maven modules, each depending on the previous:

| Module | Purpose |
|---|---|
| `ys-common` | Base classes, utils, response wrappers (`ResponseResult`, `BaseResponse`) |
| `ys-system` | Auth (Sa-Token), system CRUD (user/role/menu/dept/config), global config/exception wiring |
| `ys-module` | Business extension module (empty in open edition) |
| `ys-starter` | Application entry (`YsApplication`), aggregates all modules |

**Standard layer pattern** per feature: `controller → service/impl → mapper → mapper XML → DB`. Packages always follow `com.eric.module.<domain>.{controller,service,service/impl,mapper,entity,dto,vo}`.

**Base classes to extend:**
- `BaseController` — common handler methods
- `BaseService` — generic CRUD via MyBatis-Plus
- `BaseEntity` — audit fields (create_by, create_name, create_time, update_by, update_name, update_time, is_delete)
- `BaseEntityDTO` — DTO base

**Key custom annotations** (applied at Controller layer):

| Annotation | Effect |
|---|---|
| `@MyLog` | Records operation log asynchronously |
| `@DataPermission` | Injects dynamic SQL for data-scope filtering |
| `@AutoDict` / `@AutoEnum` | Translates dict/enum codes in response |
| `@SensitiveField` | Masks sensitive fields in response |
| `@SaCheckPermission` | Sa-Token permission gate |
| `@RateLimiter` | Request rate limiting |

**Configuration**: `ys-starter/src/main/resources/application.yml`. Contains placeholders for DB, Redis, and AI provider keys — fill in locally before running.

## Frontend Architecture

```
src/
├── api/         # Per-module API functions, use useXxxApi() naming pattern
├── views/       # Pages, organized by module (system/, home/, login/, etc.)
├── components/  # Shared: YsTable, YsDialog, YsUpload, auth, svgIcon, etc.
├── stores/      # Pinia: userInfo, themeConfig, routesList, tagsViewRoutes, etc.
├── layout/      # 5 layout variants (navBars, navMenu, routerView, etc.)
├── router/      # Vue Router config (dynamic routes loaded from backend)
├── directive/   # Custom directives
└── i18n/        # Internationalization
```

**Conventions:**
- All pages use `<script setup>` with a `name` attribute for keep-alive.
- API calls go through functions in `src/api/<module>/index.ts`; never call axios directly from views.
- Use `YsTable` for all data tables (supports auto-height, pagination, cross-page selection).
- Use `YsDialog` for modals to maintain consistent styling.
- Lazy-load non-critical components with `defineAsyncComponent`.

## Database Conventions

- Primary keys: `varchar(32)` (no auto-increment integers)
- Soft delete: `is_delete` (0 = deleted, 1 = active) — always filter with MyBatis-Plus `@TableLogic`
- All tables must have the full set of audit fields from `BaseEntity`
- Charset: `utf8mb4` / engine: `InnoDB`
- Index naming: unique → `uk_<field>`, regular → `idx_<field>`

## Gotchas

**Vite API proxy (frontend dev):** All API paths must start with `/api/` (e.g., `/api/system/user/list`). Vite strips the prefix and forwards to `VITE_API_URL` in `.env.development`. Direct calls without `/api/` will 404 in dev, and nginx must mirror the same rewrite in production.

**Open-edition annotations:** `@DataPermission` and `@SaCheckPermission` are commented out in controllers throughout `ys-system` — intentional for the open edition. Don't uncomment without also wiring the supporting infrastructure.

**Pagination field names:** `PageQuery` uses `pageNo` / `pageSize`, not MyBatis-Plus's default `current` / `size`. DTOs that embed pagination must use these names.

**Sa-Token authorization header:** The token is sent as `Authorization: <token>` — no `Bearer` prefix. This matches the backend's Sa-Token config; don't add `Bearer` when debugging or writing custom HTTP clients.

**Frontend env setup:** Before first run, verify `.env.development` has the correct `VITE_API_URL`. Default is `http://127.0.0.1:8910/yscode-open` — update if your backend runs on a different host/port.
