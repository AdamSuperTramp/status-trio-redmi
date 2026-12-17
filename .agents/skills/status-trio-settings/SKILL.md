---
name: status-trio-settings
description: Review the settings catalog and regenerate references for Status Trio Redmi.
---

Read references/index.md for the catalog. The Redmi release build never embeds a development profile. Do not modify user preferences to enable tests.

Regenerate the JSON and module tables from SettingsSemanticCatalog using SettingsSchemaExporter.write(to:). Check SettingsSchemaArtifactConsistencyTests. Use test fixtures for simulated preferences.
