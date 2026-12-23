//go:build ios

package main

/*
#include <stdlib.h>
int synth(const char*,const char*,const char*);
*/
import "C"
import (
	"errors"
	"os"
	"strings"
	"unsafe"
)

//export NevaStart
func NevaStart(res, home *C.char) *C.char {
	root = C.GoString(res)
	if os.Chdir(C.GoString(home)) != nil {
		return nil
	}
	go func() {
		if run() != nil {
			ready <- ""
		}
	}()
	return C.CString(<-ready)
}
func renderSpeech(v, t string) ([]byte, error) {
	f, e := os.CreateTemp("data", "tts-*.pcm")
	if e != nil {
		return nil, e
	}
	f.Close()
	defer os.Remove(f.Name())
	a, b, c := C.CString(v), C.CString(strings.ReplaceAll(t, " ИИ ", " искусственный интеллект ")), C.CString(f.Name())
	defer C.free(unsafe.Pointer(a))
	defer C.free(unsafe.Pointer(b))
	defer C.free(unsafe.Pointer(c))
	if C.synth(a, b, c) != 0 {
		return nil, errors.New("Установите русский голос в настройках iPhone или сократите реплику.")
	}
	x, e := os.ReadFile(f.Name())
	if e != nil {
		return nil, e
	}
	return telephonePCM(x)
}
