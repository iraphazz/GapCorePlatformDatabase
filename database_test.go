package database

import (
	"fmt"
	"io/fs"
	"regexp"
	"strings"
	"testing"
)

var name = regexp.MustCompile(`^(\d{4})_[a-z0-9_]+\.sql$`)

// Migrations must be numbered 0001, 0002, … with no gaps or duplicates, so the
// order is unambiguous and two branches can't silently claim the same number.
func TestMigrationNaming(t *testing.T) {
	entries, err := fs.ReadDir(Migrations, Dir)
	if err != nil {
		t.Fatal(err)
	}
	if len(entries) == 0 {
		t.Fatal("no migrations found")
	}
	for i, e := range entries {
		m := name.FindStringSubmatch(e.Name())
		if m == nil {
			t.Fatalf("%s: name must look like 0001_short_description.sql", e.Name())
		}
		if want := fmt.Sprintf("%04d", i+1); m[1] != want {
			t.Fatalf("%s: expected number %s (no gaps or duplicates)", e.Name(), want)
		}
		body, _ := fs.ReadFile(Migrations, Dir+"/"+e.Name())
		if strings.TrimSpace(string(body)) == "" {
			t.Fatalf("%s is empty", e.Name())
		}
	}
}
