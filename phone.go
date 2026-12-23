package main

import (
	"context"
	"errors"
	"fmt"
	"net"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/emiago/sipgo"
	"github.com/emiago/sipgo/sip"
)

type Config struct {
	Server, Login, Password, Prefix string
	Port, Timeout                   int
}

var serverRE = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9.-]{0,251}[A-Za-z0-9]$`)
var userRE = regexp.MustCompile(`^[a-zA-Z0-9._+~-]{1,120}$`)

func (c *Config) validate() error {
	c.Login = strings.TrimPrefix(strings.TrimSpace(c.Login), "sip:")
	c.Server = strings.ToLower(strings.TrimSpace(c.Server))
	if u, h, ok := strings.Cut(c.Login, "@"); ok {
		if c.Server != "" && !strings.EqualFold(h, c.Server) {
			return errors.New("Домен в логине отличается от SIP-сервера. Проверьте реквизиты.")
		}
		c.Server = strings.ToLower(h)
		c.Login = u
	}
	if !serverRE.MatchString(c.Server) || strings.Contains(c.Server, "..") || !userRE.MatchString(c.Login) || c.Password == "" || strings.ContainsAny(c.Password, "\r\n\x00") || len(c.Password) > 512 {
		return errors.New("Укажите SIP-домен без http://, логин и пароль от SIP-линии.")
	}
	if c.Port < 1 || c.Port > 65535 || c.Timeout < 10 || c.Timeout > 60 || c.Prefix != "7" && c.Prefix != "8" && c.Prefix != "+7" {
		return errors.New("Проверьте порт, формат номера и время ожидания (10–60 с).")
	}
	return nil
}

type link struct {
	cfg        Config
	ua         *sipgo.UserAgent
	cli        *sipgo.Client
	dest       string
	ip         net.IP
	contact    sip.ContactHeader
	dialogs    *sipgo.DialogClientCache
	registered bool
	registerID sip.CallIDHeader
	cseq       uint32
}

func (l *link) uri(user string) sip.Uri {
	port := l.cfg.Port
	if port == 5060 {
		port = 0
	}
	return sip.Uri{Scheme: "sip", Host: l.cfg.Server, Port: port, User: user}
}

func connect(ctx context.Context, c Config) (*link, error) {
	ctx, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()
	ips, err := net.DefaultResolver.LookupIP(ctx, "ip4", c.Server)
	if err != nil || len(ips) == 0 {
		return nil, errors.New("Не удалось найти SIP-сервер. Проверьте домен и сеть.")
	}
	dst := net.UDPAddr{IP: ips[0], Port: c.Port}
	sock, err := net.DialUDP("udp4", nil, &dst)
	if err != nil {
		return nil, errors.New("Нет маршрута до SIP-сервера.")
	}
	ip := sock.LocalAddr().(*net.UDPAddr).IP
	sock.Close()
	ua, err := sipgo.NewUA(sipgo.WithUserAgent(c.Login), sipgo.WithUserAgentHostname(c.Server))
	if err != nil {
		return nil, errors.New("Не удалось запустить SIP.")
	}
	l := &link{cfg: c, ua: ua, ip: ip, dest: dst.String()}
	ok := false
	defer func() {
		if !ok {
			ua.Close()
		}
	}()
	cli, err := sipgo.NewClient(ua, sipgo.WithClientHostname(ip.String()), sipgo.WithClientNAT(), sipgo.WithClientConnectionAddr(net.JoinHostPort(ip.String(), "0")))
	if err != nil {
		return nil, errors.New("Ошибка настройки SIP-клиента.")
	}
	l.cli = cli
	// Allocate the actual signaling socket before advertising Contact, without a second listener.
	probe := sip.NewRequest(sip.OPTIONS, l.uri(""))
	probe.SetDestination(l.dest)
	if err = sipgo.ClientRequestBuild(cli, probe); err != nil {
		return nil, errors.New("Ошибка настройки адреса SIP.")
	}
	conn, err := ua.TransportLayer().ClientRequestConnection(ctx, probe)
	if err != nil {
		return nil, errors.New("Недоступен порт UDP для SIP.")
	}
	port := conn.LocalAddr().(*net.UDPAddr).Port
	defer conn.TryClose()
	// Pin REGISTER, the initial INVITE and all challenges to this same
	// socket, including networks where a proxy sends from a different port.
	if e := sipgo.WithClientConnectionAddr(conn.LocalAddr().String())(cli); e != nil {
		return nil, errors.New("Не удалось закрепить SIP-порт.")
	}
	l.contact = sip.ContactHeader{Address: sip.Uri{Scheme: "sip", User: c.Login, Host: ip.String(), Port: port}}
	l.dialogs = sipgo.NewDialogClientCache(cli, l.contact)
	srv, err := sipgo.NewServer(ua)
	if err != nil {
		return nil, errors.New("Не удалось обработать входящие SIP-события.")
	}
	srv.OnBye(func(r *sip.Request, tx sip.ServerTransaction) {
		if err := l.dialogs.ReadBye(r, tx); err != nil {
			tx.Respond(sip.NewResponseFromRequest(r, 481, "No such dialog", nil))
		}
	})
	srv.OnOptions(func(r *sip.Request, tx sip.ServerTransaction) {
		tx.Respond(sip.NewResponseFromRequest(r, 200, "OK", nil))
	})
	srv.OnInvite(func(r *sip.Request, tx sip.ServerTransaction) {
		tx.Respond(sip.NewResponseFromRequest(r, 486, "Busy Here", nil))
	})
	if err = l.register(ctx, 300); err != nil {
		return nil, err
	}
	l.registered = true
	ok = true
	return l, nil
}

func (l *link) register(ctx context.Context, expires int) error {
	req := sip.NewRequest(sip.REGISTER, l.uri(l.cfg.Login))
	req.SetDestination(l.dest)
	req.AppendHeader(&l.contact)
	req.AppendHeader(sip.NewHeader("Expires", strconv.Itoa(expires)))
	if l.registerID != "" {
		req.AppendHeader(&l.registerID)
		req.AppendHeader(&sip.CSeqHeader{SeqNo: l.cseq, MethodName: sip.REGISTER})
	}
	res, err := l.cli.Do(ctx, req, sipgo.ClientRequestRegisterBuild)
	if err == nil && res != nil && (res.StatusCode == 401 || res.StatusCode == 407) {
		res, err = l.cli.DoDigestAuth(ctx, req, res, sipgo.DigestAuth{Username: l.cfg.Login, Password: l.cfg.Password})
	}
	if err != nil || res == nil {
		return errors.New("Нет ответа на регистрацию. Проверьте домен, UDP-порт и доступ к сети.")
	}
	l.registerID = *req.CallID()
	l.cseq = req.CSeq().SeqNo
	if res.StatusCode == 423 && expires > 0 {
		if h := res.GetHeader("Min-Expires"); h != nil {
			n, _ := strconv.Atoi(h.Value())
			if n > expires && n <= 7200 && expires == 300 {
				return l.register(ctx, n)
			}
		}
	}
	if !res.IsSuccess() {
		return fmt.Errorf("Регистрация отклонена (SIP %d). Проверьте данные линии и ограничения по IP.", res.StatusCode)
	}
	return nil
}
func (l *link) close() {
	if l.registered {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		_ = l.register(ctx, 0)
		cancel()
	}
	l.ua.Close()
}

type outcome struct{ Status, Detail, Object string }
type update func(phase, text string)

func (l *link) call(ctx context.Context, number string, clips map[string][]byte, rules Rules, event update) outcome {
	sock, err := net.ListenUDP("udp4", &net.UDPAddr{IP: l.ip})
	if err != nil {
		return outcome{Status: "Ошибка", Detail: "Недоступен порт для звука."}
	}
	defer sock.Close()
	req := sip.NewRequest(sip.INVITE, l.uri(dialNumber(number, l.cfg.Prefix)))
	req.SetDestination(l.dest)
	req.SetBody(offer(l.ip.String(), sock.LocalAddr().(*net.UDPAddr).Port))
	req.AppendHeader(sip.NewHeader("Content-Type", "application/sdp"))
	from := &sip.FromHeader{Address: sip.Uri{Scheme: "sip", User: l.cfg.Login, Host: l.cfg.Server}}
	from.Params.Add("tag", sip.GenerateTagN(16))
	req.AppendHeader(from)
	req.AppendHeader(sip.NewHeader("User-Agent", "NevaVoice/2.1"))
	wait, cancel := context.WithTimeout(ctx, time.Duration(l.cfg.Timeout)*time.Second)
	defer cancel()
	event("Подготовка вызова", "Формат "+l.cfg.Prefix+"… · ожидание "+strconv.Itoa(l.cfg.Timeout)+" с")
	d, err := l.dialogs.WriteInvite(wait, req)
	if err != nil {
		if errors.Is(err, sip.ErrUDPMTUCongestion) {
			return outcome{Status: "Ошибка", Detail: "Запрос INVITE превышает допустимый размер для UDP."}
		}
		return outcome{Status: "Ошибка", Detail: "Запрос INVITE не отправлен. Проверьте соединение и брандмауэр."}
	}
	defer d.Close()
	event("Набор номера", "INVITE отправлен. Ждём ответ АТС.")
	p := sipProgress{event: event}
	err = d.WaitAnswer(wait, sipgo.AnswerOptions{Username: l.cfg.Login, Password: l.cfg.Password, OnResponse: p.response})
	if err != nil {
		if ctx.Err() != nil {
			return outcome{Status: "Остановлен"}
		}
		var resp *sipgo.ErrDialogResponse
		if errors.As(err, &resp) {
			return p.denied(resp.Res)
		}
		if errors.Is(err, sip.ErrUDPMTUCongestion) {
			return outcome{Status: "Ошибка", Detail: "Запрос авторизации вызова превышает размер для UDP."}
		}
		if wait.Err() != nil || p.last == 0 || p.last < 200 {
			return p.timeout()
		}
		if p.last == 401 || p.last == 407 {
			return outcome{Status: "Ошибка авторизации", Detail: fmt.Sprintf("SIP %d. Проверьте разрешение на исходящие звонки и данные линии.", p.last)}
		}
		return outcome{Status: "Ошибка", Detail: "Соединение с SIP прервалось."}
	}
	if err = d.Ack(context.Background()); err != nil {
		return outcome{Status: "Ошибка", Detail: "Ошибка подтверждения вызова."}
	}
	defer func() {
		bye, stop := context.WithTimeout(context.Background(), 3*time.Second)
		defer stop()
		_ = d.Bye(bye)
	}()
	addr, pt, err := answer(d.InviteResponse.Body())
	if err != nil {
		return outcome{Status: "Нет звука", Detail: err.Error()}
	}
	talk, stop := context.WithTimeout(ctx, 150*time.Second)
	defer stop()
	off := context.AfterFunc(d.Context(), stop)
	defer off()
	session := newMedia(sock, addr, pt)
	result := session.run(talk, clips, rules, event)
	if result.Status == "" {
		switch {
		case ctx.Err() != nil:
			result.Status = "Остановлен"
		case d.Context().Err() != nil:
			result.Status = "Завершён клиентом"
		default:
			result.Status = "Лимит времени"
		}
	}
	return result
}
