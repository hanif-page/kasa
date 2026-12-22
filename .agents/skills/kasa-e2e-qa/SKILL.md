---
name: kasa-e2e-qa
description: >-
  Runs end-to-end user testing and visual self-feedback for Kasa using Docker
  Compose and the browser subagent across Phone, Tablet, and Desktop Web
  viewports. Use after implementing UI screens or before closing Phases 3, 4, or 5.
---

# Kasa End-to-End User Testing & Visual QA

## 1. Start the Full Dockerized Stack
1. Ensure local PostgreSQL, Rust backend, and Flutter Web dev server are running:
   ```bash
   docker compose up -d postgres backend web
   ```
2. Verify backend health check (`http://localhost:8080/health`) and web server readiness (`http://localhost:3000`).

## 2. Delegate Live User Testing to the `browser` Subagent
Invoke `invoke_subagent` with `TypeName: "browser"` and `Role: "Live E2E User Tester"`. Give it concrete, verifiable acceptance steps:
- **Viewport Sweep:** Test and screenshot at:
  - Phone: `390 × 844` (verify `BottomNavBar`)
  - Tablet: `1024 × 768` (verify `NavigationRail`)
  - Desktop Web: `1440 × 900` (verify `SidebarNav`)
- **Core User Journeys:**
  1. Sign in (or use local dev auth in dev mode) -> land on Pockets dashboard with zero blocking loading spinners.
  2. Create a Pocket Group and two Pockets -> verify immediate local render.
  3. Open Quick Entry -> verify strictly 4 core fields (`Amount`, `Pocket`, `Category`, `Note`) + compact Date/Time pill defaulting to Now. Log an Income and an Expense.
  4. Perform a Pocket-to-Pocket Transfer -> verify `↔` indicator and verify Analytics Income/Expense KPIs exclude the transfer.
  5. Toggle **Privacy Mode** -> verify all monetary values mask as `••••••••`.
  6. Test **Offline -> Online Sync**: toggle network offline in DevTools, log a transaction (must succeed instantly locally), restore network, verify background push completes (`POST /api/v1/sync/push` 200 OK).
  7. Trigger CSV/XLSX export and verify download succeeds offline.
  8. Toggle Pluang Investment Sync in Settings -> verify manual editability when OFF and status/reconnect UI when ON/expired.
- **Console & Network Check:** Confirm zero uncaught console errors and zero failed API calls (outside intentional offline test).

## 3. Visual Self-Feedback Against Figma
1. Compare the browser screenshots against Figma MCP `get_screenshot` for `01_Phone`, `02_Tablet`, and `03_Desktop_Web`.
2. List any layout, spacing, contrast, Light/Dark theme, or tabular-numeral discrepancies.
3. Fix every discrepancy, re-run `flutter analyze && flutter test`, and re-verify in the browser until clean.
