# Navigation — Route Registry & Policy (Non‑Breaking)

This document introduces a centralized registry of route names and a minimal policy for navigation without refactoring existing screens.

## Goals
- Single source for route strings (`lib/core/navigation/nav_routes.dart`).
- Tests to catch drift between screens’ `routeName` and registry (no runtime change).
- Keep current navigation working; no router swap or refactor in this PR.

## Verify
```
flutter test test/unit/navigation/app_routes_consistency_test.dart
```

## Notes
- Screens continue to define their own `routeName`. The registry mirrors the canonical names and is enforced via unit tests only.
- Future PRs may route all `Navigator.pushNamed` calls via the registry, but that is explicitly out of scope here.

