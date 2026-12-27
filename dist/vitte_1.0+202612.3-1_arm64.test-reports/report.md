# Vitte test report

- Started: `2026-12-24T11:16:27+00:00`
- Platform: `Linux-6.12.54-linuxkit-aarch64-with-glibc2.35` (aarch64)
- Vitte version: `1.0_12.2026_3`
- QBE: `/tmp/vitte-deb-build.danGhq1I/vitte-source/vendor/qbe/qbe`
- Duration: 163.00s
- Suite invocations: 21 (legacy scripts do not expose per-assertion counts)

| Status | Suites |
| --- | ---: |
| PASS | 21 |
| FAIL | 0 |
| SKIP | 0 |
| XFAIL | 0 |
| XPASS | 0 |
| TIMEOUT | 0 |
| CRASH | 0 |
| ERROR | 0 |

| Suite | Status | Duration | Log |
| --- | --- | ---: | --- |
| build | PASS | 0.00s | `build.log` |
| test-runner | PASS | 0.06s | `logs/02-test-runner.log` |
| fuzz-smoke | PASS | 0.06s | `logs/03-fuzz-smoke.log` |
| runtime-c | PASS | 0.00s | `logs/04-runtime-c.log` |
| memory-runtime-c | PASS | 0.00s | `logs/05-memory-runtime-c.log` |
| lexer-c | PASS | 0.00s | `logs/06-lexer-c.log` |
| parser | PASS | 0.11s | `logs/07-parser.log` |
| diagnostics | PASS | 0.31s | `logs/08-diagnostics.log` |
| core | PASS | 2.13s | `logs/09-core.log` |
| semantic | PASS | 2.22s | `logs/10-semantic.log` |
| compiler-language | PASS | 7.95s | `logs/11-compiler-language.log` |
| cli | PASS | 3.29s | `logs/12-cli.log` |
| package-manager | PASS | 10.65s | `logs/13-package-manager.log` |
| lsp | PASS | 0.68s | `logs/14-lsp.log` |
| formatter | PASS | 0.63s | `logs/15-formatter.log` |
| debugger | PASS | 0.46s | `logs/16-debugger.log` |
| editor-tools | PASS | 0.16s | `logs/17-editor-tools.log` |
| qbe-native | PASS | 29.46s | `logs/18-qbe-native.log` |
| ffi | PASS | 1.51s | `logs/19-ffi.log` |
| stdlib | PASS | 102.23s | `logs/20-stdlib.log` |
| memory-vitte | PASS | 1.06s | `logs/21-memory-vitte.log` |

Skipped suites are not counted as passes. See `report.json` and `junit.xml` for machine-readable details.
