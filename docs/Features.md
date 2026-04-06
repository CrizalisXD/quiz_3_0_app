# Feature Ownership & Structure (Non-Breaking)

Goal: clarify who owns what and keep screens/providers/widgets coherent without moving files now.

- Core areas: `core/` (config, utils, repositories), `features/*` (UI & orchestration), `screens/*` (legacy shim), `integration_test/`, `test/`.
- Ownership:
  - Auth + Session: `screens/login_screen.dart`, `screens/registration_screen.dart` (legacy) → evolve under `features/profile/*`.
  - Profile & Character: `features/profile/*`.
  - Home & Navigation: `features/home/*`, `core/navigation/*`.
  - Progress & Levels: `features/levels/*`, `core/progress/*`.
  - Quiz Flow: `features/quiz/*`.
  - Economy/Achievements/Shop: `features/{achievements,shop}/*`.
- Rules:
  - New code prefers `features/*` over `screens/*`; legacy screens can import feature controllers.
  - Shared types go to `core/domain/models/*`.
  - Route names come from `core/navigation/nav_routes.dart`.
  - Keep Map/JSON only at persistence edges.

Verification
- No runtime changes in this PR. Baseline stays green.
