---
name: figma-to-flutter
description: >-
  Implements Kasa's Flutter design system, reusable widgets, and responsive
  screens directly from Figma MCP nodes listed in docs/FIGMA_MAP.md. Use before
  creating or modifying any Flutter theme, widget, or screen in Phase 3 or 4.
---

# Figma-to-Flutter Implementation Playbook

## Prerequisite Check
1. Read `docs/FIGMA_MAP.md` and confirm the target section URL (`00_Design_System_&_Components`, `01_Phone`, `02_Tablet`, `03_Desktop_Web`) is populated (not `<PASTE_FIGMA_SECTION_...>`).
2. If the URL is still a placeholder, STOP and ask the user to paste the Figma section URL into `docs/FIGMA_MAP.md`.
3. Also load the built-in `figma-design-to-code` skill before calling `get_design_context`.

## Step-by-Step Procedure

1. **Inspect Figma Truth:**
   - Extract `fileKey` and `nodeId` from `docs/FIGMA_MAP.md`.
   - Call Figma MCP `get_design_context`, `get_variable_defs`, and `get_screenshot` for the target node.
2. **Map Tokens First (Phase 3):**
   - Translate Light and Dark color variables, radii, spacing (8px grid), borders (1px hairline), and typography (`Inter` / `Plus Jakarta Sans`) into `app/lib/theme/`.
   - Enforce `FontFeature.tabularFigures()` in a shared `TextStyle` helper for all amounts and dates.
3. **Build Reusable Primitives:**
   - `PrivacyMaskedText` (masks as `••••••••` when Privacy Mode is ON)
   - `PocketCard`, `TransactionRow`, `SyncStatusPill`, `PluangStatusBanner`
4. **Build Responsive Screens (Phase 4):**
   - Inspect `01_Phone`, `02_Tablet`, and `03_Desktop_Web` for the same screen before coding its adaptive layout (`BottomNavBar` -> `NavigationRail` -> `SidebarNav`).
   - Wire every screen to live Drift `Stream`s (zero network loading spinners).
5. **Verify:**
   - Run `docker compose run --rm flutter flutter analyze && docker compose run --rm flutter flutter test`.
   - Run `kasa-e2e-qa` to visually compare rendered screens against the Figma screenshots.
