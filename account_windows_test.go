package main

import (
	"bytes"
	"os"
	"testing"
)

func TestWindowsAccount(t *testing.T) {
	t.Chdir(t.TempDir())
	if err := os.Mkdir("data", 0700); err != nil {
		t.Fatal(err)
	}
	c := Config{Server: "example.org", Login: "123", Password: "sample-secret", Port: 5060, Timeout: 30, Prefix: "7"}
	if e := storeAccount(c); e != nil {
		t.Fatal(e)
	}
	b, e := os.ReadFile(accountPath)
	if e != nil || bytes.Contains(b, []byte(c.Password)) || savedAccount() != c {
		t.Fatal("DPAPI roundtrip failed")
	}
}
