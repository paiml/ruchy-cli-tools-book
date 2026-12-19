# Ruchy 5.0 CLI & MCP Tools Book

Verified CLI, file I/O, and MCP tool examples for **Ruchy 5.11.0** (`paiml/ruchy`).

> **4.x Edition:** Archived at tag `v4.x-archive`.

## Verify and Build

```bash
RUCHY=/path/to/ruchy ./scripts/verify-cli-book.sh --self-test
RUCHY=/path/to/ruchy ./scripts/verify-cli-book.sh
mdbook build book
```

## Ruchy 5.11.0 CLI Highlights

- `ruchy run --engine vm|jit <file>` (or `RUCHY_ENGINE=vm|jit`) lets you verify interpreter-vs-JIT parity by hand.
- Every subcommand supports `--help` / `-h` (e.g., `ruchy run --help`).
- English `.en` and spoken-style `.voice` (plain text, not audio) use a controlled English grammar with nearest-keyword typo suggestions.
