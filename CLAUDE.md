# Pixel Fox Mapper: notes for Claude sessions

Product: LED sign system for Mamfred (DTM, Chile): phone scan of WLED signs,
own ESP32 firmware with PF effects, Windows "Estudio" show designer and the
hardware **Planificador** (component library, sizing, quote / shopping list /
assembly guide PDFs, SVG import). Users are sign makers and beginners:
UI text simple, Spanish first (ES/EN via `S` / `tr()`).

## Layout
- `core/` pure Dart (no Flutter): scan, maps, effects, studio format,
  `src/planner/` (planner engine + PDFs + SVG). Tests: `cd core && dart test`.
- `app/` Flutter (Android, Windows). `cd app && flutter analyze && flutter test`.
  `lib/dev_planner.dart` opens planner screens directly (PF_TAB, PF_SCREEN=lib|svg, PF_SVG).
- `firmware/` WLED 0.15 + AudioReactive + `usermod_pixelfox` (C++). Builds only in CI.
- Release = merge to `main` with a new `version:` in `app/pubspec.yaml`; CI builds
  APK, Windows zip, firmware and publishes the GitHub release.

## Rules
- Never name other commercial LED-show products in code, docs or UI (legal request from Mamfred).
- Effects and tracks must be general for any sign (no fixed logo/text).
- Keep `defaultComponents` ids stable; users' plans and libraries refer to them.
- Electrical rules live in `calc.dart` doc comment; when changing them add a test
  in `core/test/planner_test.dart` or `review_fixes_test.dart`.
- Cloud UI check: `apt-get install libgtk-3-dev xvfb`, `flutter create --platforms=linux .`
  in `app/` (do not commit `app/linux/`), run under `Xvfb :99`, screenshot with `import`.

## Everything Claude Code (ECC) pieces used here
From github.com/affaan-m/everything-claude-code (MIT, see `.claude/ECC-LICENSE`):
- `.claude/rules/dart/*`, `.claude/rules/common/*`: coding style, testing, security.
- `.claude/skills/`: `dart-flutter-patterns`, `flutter-dart-code-review`,
  `tdd-workflow` (engine tests first), `verification-loop` (analyze + tests
  before every PR), `cpp-coding-standards` (firmware).
- `.claude/agents/`: `flutter-reviewer` (run on every PR touching Dart),
  `cpp-reviewer` (firmware), `planner`, `dart-build-resolver`.
