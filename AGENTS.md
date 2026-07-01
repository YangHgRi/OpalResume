# Repository Guidelines

## Project Overview

JadeAI is a Next.js 16 (App Router) SaaS app for building resumes with AI assistance: drag-and-drop section editing, real-time AI chat-based optimization, 50+ export templates (PDF/DOCX/HTML/TXT/JSON), and an AI mock-interview feature (JD-based interviewer personas, scoring reports). It supports SQLite (zero-config default) or PostgreSQL, dual auth modes (NextAuth v5 OAuth or browser-fingerprint anonymous access), and bilingual i18n (zh/en). AI is **user-configured** — each user supplies their own provider/API key/model in Settings; there are no server-side AI keys.

## Architecture & Data Flow

```
Browser (React 19 + Zustand)
  │  fetch / SSE
  ▼
src/middleware.ts  — next-intl locale routing, then (if AUTH_ENABLED) session-cookie gate
  ▼
src/app/api/**/route.ts  — API routes: auth via resolveUser()/getUserIdFromRequest(), try/catch → 401/400/404/500
  ▼
Service-ish logic inline in routes + src/lib/ai/*  (tools, prompts, provider selection)
  ▼
src/lib/db/repositories/*.repository.ts  — plain-object repos (findByEmail, findById, …)
  ▼
src/lib/db/index.ts  — adapter singleton, picks SQLiteAdapter or PostgreSQLAdapter by DB_TYPE
  ▼
src/lib/db/schema.ts (runtime, both DBs) / pg-schema.ts (drizzle-kit codegen only)
```

Key flows:
- **Auth**: `AUTH_ENABLED=true` → NextAuth v5 (Google OAuth), DB primary key stored as `token.userId`. `AUTH_ENABLED=false` → FingerprintJS-derived `fp_xxxx` id via Credentials provider. Both converge through `resolveUser()` in `src/lib/auth/helpers.ts`. Middleware only gates page routes; API routes resolve identity themselves.
- **AI chat**: `useChat` (`@ai-sdk/react`) → `POST /api/ai/chat` → `streamText()` with `tools` (`updateSection`, `addSection`, `rewriteText`, `suggestSkills`, `analyzeJdMatch`, `translateResume`) → `toUIMessageStreamResponse()`. Provider/model/key come from request headers (`x-provider`, `x-api-key`, `x-base-url`, `x-model`), resolved in `src/lib/ai/provider.ts`. User + assistant messages persisted to `chat_messages` (assistant saved in `onFinish`).
- **Resume editing**: edit → `resume-store` action → optimistic UI update + undo-stack push (in `editor-store`) → debounced (500ms) `PUT /api/resume/[id]`. Section `content` is one JSONB/json column per section (not per-field tables), so new section types need no migration.
- **PDF export**: two paths — client preview via `@react-pdf/renderer`, and server-side high-fidelity export via Puppeteer Core + `@sparticuz/chromium` (`src/lib/pdf/generate-pdf.ts`) hit at `GET /api/resume/[id]/export?format=pdf`. Export CSS is pre-compiled at build time (see `scripts/build-export-css.ts`) into `src/lib/pdf/export-tailwind-css.ts` because Chrome's print engine breaks on Tailwind's `@layer` wrapper.
- **Interview mode**: `interview-store` + `use-interview-chat.ts` drive a chat-style mock interview against persona prompts in `src/lib/interview/interviewers.ts`, scored via `interview-report-schema.ts`.

## Key Directories

| Path | Purpose |
|---|---|
| `src/app/[locale]/` | Public pages, one tree per locale prefix (`/zh/...`, `/en/...`): landing, `(auth)/login`, `dashboard`, `editor/[id]`, `templates`, `interview/**`, `preview/[id]`, `share/[token]`, `linkedin-photo`. |
| `src/app/api/` | Route handlers grouped by domain: `auth/`, `ai/` (chat, generate-resume, jd-analysis, grammar-check, translate, cover-letter, models), `resume/` (CRUD + `export/` with 50+ per-template files), `interview/`, `user/`, `share/`. |
| `src/lib/ai/` | Provider selection (`provider.ts`), tool-calling (`tools.ts`), system prompts (`prompts.ts`, `interview-prompts.ts`), Zod schemas per AI feature. |
| `src/lib/db/` | `schema.ts` (SQLite, used at runtime by both DBs), `pg-schema.ts` (Postgres, drizzle-kit codegen only), `adapters/{sqlite,postgresql}.ts`, `repositories/*.repository.ts`, `index.ts` (adapter singleton + `dbReady`), `seed.ts`. |
| `src/lib/auth/` | NextAuth v5 config (`config.ts`), `helpers.ts` (`resolveUser`, `getCurrentUserId`, `getUserIdFromRequest`), barrel `index.ts`. |
| `src/lib/interview/` | Interviewer personas (`interviewers.ts`), `round-status.ts` (pure logic, has tests), constants. |
| `src/lib/pdf/` | Puppeteer PDF generation, pre-compiled export CSS. |
| `src/stores/` | 6 Zustand stores: `resume-store`, `editor-store`, `settings-store`, `ui-store`, `interview-store`, `tour-store`. |
| `src/hooks/` | Client hooks: AI chat wrappers (`use-ai-chat.ts`, `use-interview-chat.ts`), resource hooks (`use-resume.ts`, `use-editor.ts`, `use-pdf-export.ts`), utilities (`use-auth.ts`, `use-fingerprint.ts`, `use-media-query.ts`). |
| `src/types/` | Domain types, one file per domain: `resume.ts`, `interview.ts`, `ai.ts`, `editor.ts`, `auth.ts`. No barrel — import directly (`@/types/resume`). |
| `src/components/ui/` | shadcn/ui primitives (new-york style, Radix-based). |
| `src/components/{editor,interview,dashboard,landing,preview,auth,ai,layout,settings,tour}/` | Feature components, consistently built on `components/ui/*`. |
| `src/i18n/` | next-intl setup: `config.ts` (locales), `routing.ts` (`Link`/`useRouter`/`redirect` — import from here, not `next-intl` directly), `request.ts` (loads `messages/<locale>.json`). |
| `messages/{zh,en}.json` | Translation strings, nested by feature (`editor.toolbar.undo`, `interview.lobby.status.preparing`). |
| `drizzle/migrations/` vs `drizzle/pg-migrations/` | Generated migrations, SQLite vs Postgres respectively. |
| `docs/superpowers/{specs,plans}/` | Feature design specs and their implementation plans (dated filenames). |
| `docs/research/` | Standalone research notes (WeChat login/pay integration feasibility). |
| `scripts/` | `build-export-css.ts` (prebuild step, compiles Tailwind for PDF export), `batch-export.sh` (dev tool: export one resume to all 50 templates). |

## Development Commands

```bash
pnpm dev              # next dev --turbopack
pnpm build            # runs prebuild (build:export-css) then next build
pnpm start            # start production server
pnpm lint             # eslint (flat config, eslint-config-next core-web-vitals + typescript)
pnpm type-check       # tsc --noEmit
pnpm test             # vitest run
pnpm test:watch       # vitest watch mode

pnpm db:generate      # drizzle-kit generate (SQLite, default config)
pnpm db:generate:pg   # drizzle-kit generate --config drizzle-pg.config.ts (Postgres)
pnpm db:migrate       # drizzle-kit migrate
pnpm db:studio        # drizzle-kit studio
pnpm db:seed          # tsx src/lib/db/seed.ts
```

Docker: `Dockerfile` is a 3-stage build (deps → builder → runner) producing a Next.js `standalone` server image with Chromium + CJK fonts baked in for PDF export; `docker_run_local.sh` shows a local run example (mounts `./jadeai-data:/app/data` for SQLite persistence). CI (`.github/workflows/publish.yml`) builds/pushes multi-arch images on push to `main` or `v*` tags.

## Code Conventions & Common Patterns

**File naming**: kebab-case for non-component TS files (`round-status.ts`, `generate-pdf.ts`, `use-ai-chat.ts`); PascalCase-ish component files import as PascalCase but files may be kebab-case too — check the sibling directory before adding a new one. DB columns are `snake_case` in both schemas.

**Path alias**: single alias `@/*` → `./src/*` (see `tsconfig.json`). No other aliases exist — don't invent nested aliases.

**Zustand stores** (`src/stores/*.ts`) — plain `create<T>()((set, get) => ({...}))`, no `persist`/`devtools` middleware:
```ts
export const useEditorStore = create<EditorStore>((set, get) => ({
  selectedSectionId: null,
  selectSection: (id) => set({ selectedSectionId: id, selectedItemId: null }),
  reset: () => set({ /* initial state */ }),
}));
```
Internal-only fields prefixed `_` (`_hydrated`, `_syncing`). Cross-store reads use `otherStore.getState()`. Export name is always `use<Pascal>Store`.

**Hooks** (`src/hooks/use-*.ts`) — always `'use client'`, exported as `useCamelCase`, take an options object, return an object (never a tuple):
```ts
export function useAIChat({ resumeId, sessionId, selectedModel }: UseAIChatOptions) {
  const modelRef = useRef(selectedModel); // avoid stale closures in callbacks
  const { messages, sendMessage, status } = useChat({ id: sessionId, transport });
  return { messages, sendMessage, status, ... };
}
```

**Types** (`src/types/*.ts`) — one file per domain, `interface` preferred over `type` (unions are the exception, e.g. `SectionContent` discriminated union). No barrel file; import directly: `import type { ResumeSection } from '@/types/resume'`.

**i18n** — `useTranslations('namespace')` from `next-intl`, dot-path scoping supported (`useTranslations('editor.toolbar')`); routing primitives (`Link`, `useRouter`, `redirect`) come from `@/i18n/routing`, not `next-intl` directly. Adding a UI string means adding the same key to **both** `messages/zh.json` and `messages/en.json`.

**API routes** — consistent shape across `src/app/api/**/route.ts`:
```ts
export async function POST(request: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  try {
    const user = await resolveUser(fingerprint);
    if (!user) return new Response('Unauthorized', { status: 401 });
    // validate (manual guards; Zod schemas for AI routes), then business logic
    return NextResponse.json({ ... });
  } catch (error) {
    if (error instanceof AIConfigError) return new Response(JSON.stringify({ error: error.message }), { status: 401 });
    console.error('POST /api/... error:', error);
    return new Response('Internal server error', { status: 500 });
  }
}
```
Status conventions: 401 auth/AI-config, 400 invalid input, 404 not found, 429 rate limit, 500 catch-all with `console.error` first.

**AI tools** (`src/lib/ai/tools.ts`) — `tool()` from `ai` + Zod (`zod/v4`) input schemas; never throw from `execute`, return `{ success: boolean, error?: string }` instead. Repository calls go through `src/lib/db/repositories/*`, never raw `db` queries inside tools.

**DB layer** — runtime code always imports tables from `src/lib/db/schema.ts` (SQLite dialect), even when running against Postgres; `pg-schema.ts` exists only so drizzle-kit can generate Postgres migrations. Never import from `pg-schema.ts` in application code. Repositories are plain objects (`export const xRepository = { findById, ... }`), not classes; single-row lookups return `result[0] || null`.

**Error handling** — `AIConfigError` (`src/lib/ai/provider.ts`) is the only custom Error subclass; reuse it rather than adding new error types for AI/config failures. Client-side: `toast.error()` (sonner) for user-facing errors. Root render errors caught by `src/app/global-error.tsx`; segment-level boundaries (e.g. `src/app/[locale]/editor/[id]/error.tsx`) can special-case messages (e.g. stale Server Action after a deploy).

**Component organization** — `src/components/ui/` is shadcn-generated (`components.json`: style `new-york`, Tailwind v4 CSS-driven, no `tailwind.config.ts`); feature directories (`editor/`, `interview/`, `dashboard/`, etc.) consistently build on top of `ui/*`, never duplicate a primitive. Check `src/components/ui/` before adding a new low-level UI primitive.

## Important Files

- `src/middleware.ts` — locale detection + auth gate (matcher: `/`, `/(zh|en)/:path*`, `/share/:path*`); API routes are excluded and handle auth themselves.
- `src/lib/db/index.ts` — DB adapter singleton; selects SQLite vs Postgres via `DB_TYPE` env var, exports `db` and `dbReady`.
- `src/lib/auth/config.ts` — NextAuth v5 setup; `jwt` callback creates a DB user + sample resume on first Google sign-in.
- `src/lib/ai/provider.ts` — per-request AI provider/model resolution from headers; no server-side AI keys.
- `src/app/api/ai/chat/route.ts` — canonical `streamText` + tool-calling + persistence pattern to copy for new AI endpoints.
- `next.config.ts` — `output: 'standalone'` (Docker), `serverExternalPackages: ['better-sqlite3', 'puppeteer-core', '@sparticuz/chromium-min']`, wrapped with `withNextIntl`.
- `drizzle.config.ts` / `drizzle-pg.config.ts` — must be kept schema-equivalent by hand; there is no automated sync between `schema.ts` and `pg-schema.ts`.
- `components.json` — shadcn config (new-york style, `@/components/ui` alias, no separate Tailwind config file).
- `.env.example` — required vars: `APP_NAME`, `AUTH_ENABLED`, `AUTH_SECRET`, `GOOGLE_CLIENT_ID`/`GOOGLE_CLIENT_SECRET`, `DB_TYPE`, `DATABASE_URL`, `SQLITE_PATH`, `DEFAULT_LOCALE`.

## Runtime/Tooling Preferences

- **Package manager**: pnpm (`packageManager: pnpm@10.29.2` pinned in `package.json`). `pnpm-workspace.yaml` is **not** a monorepo config — it's used solely for `onlyBuiltDependencies` (native postinstall allowlist for `better-sqlite3`, `sharp`, `@swc/core`, `esbuild`, `@parcel/watcher`, `unrs-resolver`). Don't add a `packages:` field expecting monorepo behavior.
- **Node**: Dockerfile uses `node:22-alpine`; no `.nvmrc` found — match that version locally if in doubt.
- **Script runner**: `tsx` for one-off TS scripts (`scripts/build-export-css.ts`, `src/lib/db/seed.ts`), not `ts-node`.
- **TypeScript**: `strict: true`, target `ES2017`, `moduleResolution: bundler`, single path alias `@/*`.
- **Linting**: ESLint flat config (`eslint.config.mjs`) composing `eslint-config-next`'s `core-web-vitals` + `typescript` presets only — no custom rules layered on top; don't add ad hoc rule overrides without checking this file first.
- **Styling**: Tailwind CSS v4 (CSS-driven config, no `tailwind.config.ts`); shadcn "new-york" style with Radix UI primitives and `lucide-react` icons.

## Testing & QA

- **Framework**: Vitest (`vitest.config.ts`) — `node` environment (no DOM/jsdom), `vite-tsconfig-paths` plugin resolves `@/*` automatically, includes `src/**/*.test.ts(x)`.
- **Current coverage is thin**: only two test files exist — `src/lib/interview/round-status.test.ts` (pure function) and `src/lib/ai/tools.test.ts` (AI tool schema validation with mocked repositories). No component/UI tests, no test DB, no Playwright setup.
- **Conventions to follow when adding tests**:
  - `describe`/`it` + `expect` from `vitest` (not bare `test()`).
  - Mock repositories with `vi.mock('@/lib/db/repositories/x.repository', () => ({ xRepository: { method: vi.fn(...) } }))`, hoisted above imports.
  - Use `beforeEach` to reset any in-memory fake store for isolation.
  - Prefer testing pure functions and tool `execute` logic directly over mocking the AI SDK's `streamText`.
- **Before shipping a change**: `pnpm lint`, `pnpm type-check`, `pnpm test` (run only tests you touched/added unless asked for the full suite, per project convention). No CI workflow currently runs these on PRs — `.github/workflows/publish.yml` only builds/pushes Docker images; `issue-spam-guard.yml` is unrelated (AI issue-spam moderation).
