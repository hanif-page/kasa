# Kasa Flutter App Rules (`app/`)

- **Stack:** Flutter (iOS, Android, Tablet, Web/PWA) + Drift SQLite (native + `sqlite3.wasm` on Web) + `fl_chart`.
- **Docker Execution:** Run analyze/test/build via `docker compose run --rm flutter <cmd>`.
- **Zero Network Loading:** UI widgets MUST subscribe exclusively to Drift `Stream`s. Never `await` an HTTP call before rendering a screen or updating UI state after a write.
- **Money Types:** Always `int` (minor units). Never `double` for balances, totals, or transaction amounts (only convert to `double` at the final `fl_chart` coordinate boundary).
- **Typography:** Every monetary text and date/time MUST apply `fontFeatures: [FontFeature.tabularFigures()]`.
- **Privacy Mode:** Every monetary display MUST render through `PrivacyMaskedText` so toggling Privacy Mode masks all cards, rows, KPIs, and chart labels as `••••••••`.
- **Figma MCP Mandatory:** Before creating or modifying any theme token, widget, or screen, read `docs/FIGMA_MAP.md` and inspect the corresponding `node-id` via Figma MCP (`get_design_context` + `get_screenshot`). Never hardcode ad-hoc hex colors outside the generated `ThemeData` / `ThemeExtension`.
- **Gate:** Every change must pass `flutter analyze && flutter test`.
