//go:build ios

package main

/*
#include <stdlib.h>
#include "vosk_api.h"
*/
import "C"
import (
	"encoding/json"
	"errors"
	"path/filepath"
	"strings"
	"sync"
	"unsafe"
)

var model *C.VoskModel
var modelLock sync.Mutex

func initModel() error {
	modelLock.Lock()
	defer modelLock.Unlock()
	if model != nil {
		return nil
	}
	C.vosk_set_log_level(-2)
	path := C.CString(filepath.Join(root, "ru"))
	defer C.free(unsafe.Pointer(path))
	model = C.vosk_model_new(path)
	if model == nil {
		return errors.New("Не удалось открыть встроенную модель Vosk.")
	}
	return nil
}

type decoder struct {
	h    *C.VoskRecognizer
	last int16
}

func newDecoder(extras map[string]string) (*decoder, error) {
	if err := initModel(); err != nil {
		return nil, err
	}
	phrases := strings.Split(dictionary, "\n")
	for _, words := range extras {
		for _, w := range strings.Split(words, ",") {
			if n := norm(w); n != "" {
				phrases = append(phrases, n)
			}
		}
	}
	grammar, _ := json.Marshal(phrases)
	g := C.CString(string(grammar))
	defer C.free(unsafe.Pointer(g))
	h := C.vosk_recognizer_new_grm(model, 16000, g)
	if h == nil {
		return nil, errors.New("Ошибка запуска распознавания речи.")
	}
	return &decoder{h: h}, nil
}
func openDecoder() (*decoder, error) {
	if e := initModel(); e != nil {
		return nil, e
	}
	h := C.vosk_recognizer_new(model, 16000)
	if h == nil {
		return nil, errors.New("Не удалось запустить распознавание свободной речи.")
	}
	return &decoder{h: h}, nil
}
func (d *decoder) close() { C.vosk_recognizer_free(d.h) }
func recognized(raw string) string {
	var x struct{ Text string }
	json.Unmarshal([]byte(raw), &x)
	return x.Text
}
func (d *decoder) feed(pcm []int16) (string, error) {
	if len(pcm) == 0 {
		return "", nil
	}
	// Match the acoustic model's 16 kHz sample rate to narrowband telephone audio.
	out := make([]int16, 2*len(pcm))
	for i, x := range pcm {
		out[2*i] = int16((int32(x) + int32(d.last)) / 2)
		out[2*i+1] = x
		d.last = x
	}
	switch C.vosk_recognizer_accept_waveform_s(d.h, (*C.short)(unsafe.Pointer(&out[0])), C.int(len(out))) {
	case -1:
		return "", errors.New("Ошибка обработки звука.")
	case 1:
		return recognized(C.GoString(C.vosk_recognizer_result(d.h))), nil
	}
	return "", nil
}
func (d *decoder) finish() string { return recognized(C.GoString(C.vosk_recognizer_final_result(d.h))) }

// Phrase bias for short replies over G.711. An unknown token is essential:
// without it Vosk tries to force even noise into a word from the list.
const dictionary = `да
да удобно
да конечно
да говорите
да слушаю
да можно
можно
можно сейчас
конечно
хорошо
давайте
да хочу
очень хочется
согласен
согласна
интересно
готов
алло
здравствуйте
добрый день
а кто это
извините
пожалуйста
спасибо
не знаю
квартира
квартиру
в квартире
у меня квартира
у меня дом
дом
частный дом
загородный дом
для дома
на даче
дачу
коттедж
офис
магазин
на склад
помещение
коммерческий объект
кафе
салон
у нас бизнес
охранять
охрану
уже есть охрана
у нас уже есть охрана
у меня есть охрана
другая компания
уже подключена сигнализация
уже стоит сигнализация
уже подключены
у нас другой чоп
мы под охраной
уже охраняют
у меня уже стоит
это слишком дорого
очень дорого
это дорого
дороговато
сколько стоит
а сколько это будет стоить
сколько стоит охрана
цена
какая цена
по цене
какая стоимость
сколько в месяц
сколько платить
дешевле
сколько денег
нет денег
какие тарифы
сейчас занят
я занят
занята
мне неудобно говорить
сейчас неудобно
мне сейчас не удобно
не могу говорить
нет времени
я за рулём
давайте позже
не сейчас
перезвоните позже
позвоните позже
я подумаю
не хочу чтобы вы мне звонили
руки заняты
какая заявка
перезвоните мне пожалуйста
перезвоните завтра
пусть позвонит специалист
позовите оператора
соедините с менеджером
хочу поговорить с человеком
нет
нет спасибо
не надо
не нужно
мне не интересно
мне неинтересно
мне это не нужно
не хочу
не готов
не актуально
не согласен
отказываюсь
до свидания
больше не звоните мне
не надо мне звонить
не звоните
мне больше не звоните
не звони
перестаньте звонить
не беспокойте меня
удалите мой номер
уберите номер из базы
я не оставлял заявку
никакой заявки не оставляла
вы ошиблись номером
откуда у вас мой номер
оставьте сообщение после сигнала
абонент недоступен
автоответчик
вам отвечает голосовой помощник
москва
в москве
московская область
в московской области
питер
санкт петербург
в петербурге
краснодар
южный федеральный округ
сколько стоит в москве
сколько стоит в месяц
сколько стоит охрана магазина
у меня магазин
как работает сигнализация
как быстро приедет группа
видеонаблюдение
камеры
тревожная кнопка
защита входа
пультовая охрана
пост охраны
у меня есть собака
что если отключат свет
нет интернета
я подумаю
до свидания
до связи
всего доброго
всего хорошего
пока
спасибо до свидания
да давайте
да подготовьте расчет
завтра утром
завтра вечером
[unk]`
