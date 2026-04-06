# Analyzer Policy (Non-Breaking)

Purpose: document recommended lints without changing the current `analysis_options.yaml` to keep the build stable.

- Default: keep current `analysis_options.yaml`.
- Optional (opt‑in): `analysis_options_strict.yaml` (not enabled by default).
- Scope: style/readability/safety; avoid rules that require sweeping refactors.

Verify
```
flutter analyze
```

Next steps (future PR)
- Introduce CI job that runs `flutter analyze` separately from tests.
- Promote a subset of strict rules once noise is addressed.
