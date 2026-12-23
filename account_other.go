//go:build !windows

package main

import "errors"

func lockDesktop() (func(), error) { return func() {}, nil }
func storeAccount(Config) error {
	return errors.New("Защищённое хранилище доступно в Windows.")
}
func savedAccount() Config { return Config{} }
