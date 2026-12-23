package main

import (
	"encoding/json"
	"golang.org/x/sys/windows"
	"os"
	"unsafe"
)

func lockDesktop() (func(), error) {
	name, err := windows.UTF16PtrFromString("Local\\NEVA-Desktop-6")
	if err != nil {
		return nil, err
	}
	h, err := windows.CreateMutex(nil, false, name)
	if err != nil {
		if h != 0 {
			windows.CloseHandle(h)
		}
		return nil, err
	}
	return func() { windows.CloseHandle(h) }, nil
}

func protect(data []byte, encrypt bool) ([]byte, error) {
	in := windows.DataBlob{Size: uint32(len(data)), Data: &data[0]}
	var out windows.DataBlob

	var err error
	if encrypt {
		err = windows.CryptProtectData(&in, nil, nil, 0, nil, windows.CRYPTPROTECT_UI_FORBIDDEN, &out)
	} else {
		err = windows.CryptUnprotectData(&in, nil, nil, 0, nil, windows.CRYPTPROTECT_UI_FORBIDDEN, &out)
	}
	if err != nil {
		return nil, err
	}
	defer windows.LocalFree(windows.Handle(unsafe.Pointer(out.Data)))
	return append([]byte(nil), unsafe.Slice(out.Data, out.Size)...), nil
}
func storeAccount(c Config) error {
	data, e := json.Marshal(c)
	if e != nil {
		return e
	}
	b, e := protect(data, true)
	if e != nil {
		return e
	}
	return saveFile(accountPath, b)
}
func savedAccount() Config {
	data, e := os.ReadFile(accountPath)
	if e != nil || len(data) == 0 {
		return Config{}
	}
	raw, e := protect(data, false)
	if e != nil {
		return Config{}
	}
	var c Config
	if json.Unmarshal(raw, &c) != nil || c.validate() != nil {
		return Config{}
	}
	return c
}
