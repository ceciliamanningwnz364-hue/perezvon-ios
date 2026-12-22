package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestLocalInterface(t *testing.T) {
	file := os.Getenv("NEVA_UI_TEST")
	if file == "" || !filepath.IsAbs(file) {
		t.Skip("set NEVA_UI_TEST to a temporary path")
	}
	t.Chdir(t.TempDir())
	go func() { _ = os.WriteFile(file, []byte(<-ready), 0600) }()
	if e := run(); e != nil {
		t.Fatal(e)
	}
}
