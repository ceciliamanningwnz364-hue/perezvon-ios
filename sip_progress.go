package main

import (
	"fmt"
	"github.com/emiago/sipgo/sip"
	"regexp"
	"strconv"
	"strings"
)

// Only allow-listed codes and our own descriptions go into the diagnostic.
// Never use a raw SIP reason, extension, header, address or credential here.
var reasonCause = regexp.MustCompile(`(?i)\bQ\.850\s*;\s*cause\s*=\s*"?([0-9]{1,3})\b`)

func cause(r *sip.Response) string {
	for _, h := range r.GetHeaders("Reason") {
		if m := reasonCause.FindStringSubmatch(h.Value()); len(m) == 2 {
			n, _ := strconv.Atoi(m[1])
			if n > 0 && n <= 127 {
				return " · Q.850 " + strconv.Itoa(n)
			}
		}
	}
	return ""
}
func sipHint(n int) string {
	switch n {
	case 100:
		return "АТС обрабатывает вызов. Сигнала вызова пока нет."
	case 180:
		return "АТС сообщает о вызове абонента. Фактический звонок телефона подтвердить нельзя."
	case 181:
		return "АТС перенаправила вызов."
	case 182:
		return "АТС поставила вызов в очередь."
	case 183:
		return "Идёт соединение. Возможен голосовой ответ оператора связи."
	case 200:
		return "Канал открыт. Ответить мог человек, автоответчик или АТС."
	case 401, 407:
		return "АТС запросила авторизацию исходящего вызова."
	case 402:
		return "Проверьте баланс и оплату услуг в Mango."
	case 403, 603:
		return "Проверьте права на исходящие, привязку номера и ограничения линии в Mango."
	case 404, 484, 604:
		return "Проверьте номер и формат набора (7, 8 или +7) по правилам вашей АТС."
	case 408, 504:
		return "Время ожидания истекло на стороне оператора."
	case 480, 410:
		return "Абонент недоступен. Проверьте маршрут и доступность номера."
	case 486, 600:
		return "Линия занята. Для теста нужен отдельный мобильный номер."
	case 487:
		return "Обработка вызова прервана."
	case 488, 415, 606:
		return "Проверьте разрешение G.711 A-law или µ-law в настройках линии."
	case 500, 502, 503:
		return "Ошибка АТС или маршрута оператора. Проверьте историю исходящих в Mango."
	}
	if n >= 300 && n < 400 {
		return "АТС предложила другой адрес. Автоматический переход отключён."
	}
	return "Проверьте этот код в журнале исходящих вызовов Mango."
}

type sipProgress struct {
	last           int
	ringing, early bool
	event          update
}

func (p *sipProgress) response(r *sip.Response) error {
	n := r.StatusCode
	if n == p.last && n < 200 {
		return nil
	}
	p.last = n
	phase := "Ответ АТС"
	switch n {
	case 100:
		phase = "Обработка вызова"
	case 180:
		p.ringing = true
		phase = "Ожидание ответа"
	case 183:
		p.early = true
		phase = "Соединение с сетью"
	case 401, 407:
		phase = "Авторизация вызова"
	case 200:
		phase = "Соединение установлено"
	}
	p.event(phase, fmt.Sprintf("SIP %d%s · %s", n, cause(r), sipHint(n)))
	return nil
}
func (p *sipProgress) timeout() outcome {
	switch {
	case p.ringing:
		return outcome{Status: "Нет ответа", Detail: "Получен SIP 180. Если телефон молчал, проверьте переадресацию, фильтр спама и детализацию Mango."}
	case p.early:
		return outcome{Status: "Нет ответа", Detail: "Получен SIP 183 без подтверждения вызова. Проверьте направление и результат в детализации Mango."}
	case p.last > 0:
		return outcome{Status: "Нет ответа", Detail: fmt.Sprintf("Последний ответ SIP %d. АТС не подтвердила вызов. Проверьте исходящий маршрут в Mango.", p.last)}
	default:
		return outcome{Status: "Нет ответа", Detail: "Нет ответа на INVITE. Проверьте исходящие в Mango, адрес сервера и прохождение SIP/UDP."}
	}
}
func (p *sipProgress) denied(r *sip.Response) outcome {
	code := r.StatusCode
	status := map[int]string{486: "Занято", 600: "Занято", 480: "Недоступен", 408: "Нет ответа", 404: "Номер не найден", 603: "Отклонён", 487: "Отменён", 403: "Запрещено", 488: "Нет кодека", 401: "Ошибка авторизации", 407: "Ошибка авторизации"}[code]
	if status == "" {
		status = "Ошибка"
	}
	hint := sipHint(code)
	if code == 401 || code == 407 {
		hint = "Не удалось подтвердить исходящий вызов. Проверьте логин и права SIP-линии."
	}
	return outcome{Status: status, Detail: strings.TrimSpace(fmt.Sprintf("SIP %d%s · %s", code, cause(r), hint))}
}
