// Package database is the single source of truth for the GapCore PostgreSQL
// schema. The backend imports a pinned version of this module and applies
// Migrations on startup.
//
// Rules:
//   - one file per change, named NNNN_short_description.sql, numbered in order;
//   - forward-only: never edit or delete a migration that was released (tagged);
//     fix it with a new file;
//   - each file runs inside a single transaction.
package database

import "embed"

// Migrations holds migrations/*.sql, applied in filename order.
//
//go:embed migrations/*.sql
var Migrations embed.FS

// Dir is the directory inside Migrations that holds the files.
const Dir = "migrations"
