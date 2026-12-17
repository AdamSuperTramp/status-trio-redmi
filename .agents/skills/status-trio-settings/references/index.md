# status-trio-settings references

Generated from `SettingsSemanticCatalog` at schema version 1. Regenerate rather
than hand-editing the JSON.

## Files

| File | Contents |
|---|---|
| `settings-schema.json` | All user-visible setting descriptors. |
| `feature-registry.json` | User-facing features, their parent `requires`, and the mutations they emit. |
| `capability-registry.json` | Environment capabilities (`ui.liquidGlass`, `hardware.hasBattery`, `permission.bluetooth`, …). |
| `action-registry.json` | One-shot operations (never auto-run by a profile). |
| `dev-profile.schema.json` | JSON Schema for `.dev-profile.json`. |
| `modules/<module>.md` | Per-module setting tables: general, panel, icon, hardware, battery, bluetooth, audio, brightness. |
| `dependency-rules.md` | Dependency, conflict and connected-change rules in prose. |
| `examples.md` | Worked `.dev-profile.json` examples. |

## Regenerating

The exporter lives at
`Sources/StatusTrioCore/Settings/Schema/SettingsSchemaExporter.swift` and is pure
`Foundation`. To refresh these artifacts, run it against the current catalog
(pass the app version and output dir). Do not commit hand edits to the `.json`
or `modules/*.md` files — change the catalog and regenerate.
