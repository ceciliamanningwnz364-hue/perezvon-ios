package main

import (
	"bytes"
	"context"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/emiago/sipgo/sip"
	"github.com/icholy/digest"
	"github.com/zaf/g711"
)

func loop(t *testing.T) *net.UDPConn {
	s, e := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(func() { s.Close() })
	return s
}

// Minimal local registrar and answering phone. No external traffic or credentials.
func TestLocalSIP(t *testing.T) {
	for _, mode := range []string{"busy", "cancel", "dialog", "voice", "long", "forbidden", "early"} {
		t.Run(mode, func(t *testing.T) {
			var sample []byte
			if mode == "voice" {
				path := os.Getenv("VOICE_SAMPLES")
				if path == "" {
					t.Skip("set VOICE_SAMPLES for a spoken opt-out test using 02.wav")
				}
				b, e := os.ReadFile(filepath.Join(path, "02.wav"))
				if e != nil {
					t.Fatal(e)
				}
				sample = g711.EncodeAlaw(b[bytes.Index(b, []byte("data"))+8:])
			}
			srv := loop(t)
			audio := loop(t)
			cfg := Config{Server: "127.0.0.1", Port: srv.LocalAddr().(*net.UDPAddr).Port, Login: "neva", Password: "local-test", Prefix: "7", Timeout: 10}
			if mode == "long" {
				cfg.Login = "office-city-test-sip-account-1234567"
			}
			ctx, cancel := context.WithTimeout(context.Background(), 12*time.Second)
			defer cancel()
			result := make(chan outcome, 1)
			events := make(chan string, 40)
			go func() {
				l, e := connect(ctx, cfg)
				if e != nil {
					result <- outcome{Status: "Ошибка", Detail: e.Error()}
					return
				}
				if mode == "long" {
					l.cfg.Server = "example-test-organization.mangosip.ru"
				}
				clips := map[string][]byte{}
				for _, s := range scenario {
					clips[s.ID] = bytes.Repeat([]byte{0x41, 0x04}, 2400)
				}
				out := l.call(ctx, "79000000000", clips, Rules{}, func(phase, text string) {
					events <- phase + ":" + text
					if mode == "cancel" && phase == "Ожидание ответа" {
						cancel()
					}
				})
				l.close()
				result <- out
			}()
			var source *net.UDPAddr
			var invite *sip.Request
			var registered, answered, received, bye, unreg, ack, canceled bool
			var sequence uint32
			challenge := `Digest realm="local", nonce="check", algorithm=MD5, qop="auth"`
			if mode == "long" {
				challenge = `Digest realm="example-test-organization.mangosip.ru", nonce="0123456789abcdef0123456789abcdef0123456789abcdef", opaque="0123456789abcdef01234567", algorithm=MD5, qop="auth"`
			}
			var peer *net.UDPAddr
			send := func(r *sip.Request, code int, sdpBody []byte) {
				res := sip.NewResponseFromRequest(r, code, "Test", sdpBody)
				res.To().Params.Add("tag", "one")
				if code == 401 {
					res.AppendHeader(sip.NewHeader("WWW-Authenticate", challenge))
				}
				if code == 407 {
					res.AppendHeader(sip.NewHeader("Proxy-Authenticate", challenge))
				}
				if code == 403 {
					res.AppendHeader(sip.NewHeader("Reason", `Q.850;cause=21;text="hidden"`))
				}
				if sdpBody != nil {
					res.AppendHeader(sip.NewHeader("Contact", fmt.Sprintf("<sip:local@%s>", srv.LocalAddr())))
					res.AppendHeader(sip.NewHeader("Content-Type", "application/sdp"))
				}
				_, e := srv.WriteToUDP([]byte(res.String()), source)
				if e != nil {
					t.Fatal(e)
				}
			}
			var buf [4096]byte
			end := time.Now().Add(14 * time.Second)
			var sent int
			for time.Now().Before(end) {
				select {
				case out := <-result:
					t.Log(out)
					if !registered || !unreg {
						t.Fatal("missing REGISTER")
					}
					switch mode {
					case "forbidden":
						if out.Status != "Запрещено" || !strings.Contains(out.Detail, "SIP 403 · Q.850 21") || strings.Contains(out.Detail, "hidden") {
							t.Fatal(out)
						}
					case "busy", "long":
						if out.Status != "Занято" {
							t.Fatal(out)
						}
					case "cancel":
						if !canceled || out.Status != "Остановлен" {
							t.Fatal(out)
						}
					default:
						if !answered || !received || !ack || !bye {
							t.Fatal("incomplete SIP/RTP dialog", answered, received, ack, bye)
						}
						if mode == "voice" && out.Status != "Не звонить" {
							t.Fatal("opt-out not detected", out)
						}
					}
					return
				case ev := <-events:
					t.Log(ev)
					if (mode == "dialog" || mode == "early") && ev == "Слушает клиента:" {
						cancel()
					}
				default:
				}
				srv.SetReadDeadline(time.Now().Add(15 * time.Millisecond))
				n, src, e := srv.ReadFromUDP(buf[:])
				if e != nil {
					if peer != nil {
						audio.SetReadDeadline(time.Now().Add(9 * time.Millisecond))
						n, _, e = audio.ReadFromUDP(buf[:])
						if e == nil && n == 172 {
							if !received && buf[12] == g711.EncodeAlawFrame(1089) {
								received = true
							}
							if mode == "voice" && received {
								var payload []byte
								if sent < len(sample) {
									payload = sample[sent:min(len(sample), sent+160)]
									sent += len(payload)
								} else {
									payload = bytes.Repeat([]byte{0xd5}, 160)
								}
								copy(buf[12:], payload)
								audio.WriteToUDP(buf[:12+len(payload)], peer)
							}
						}
					}
					continue
				}
				source = src
				m, e := sip.ParseMessage(buf[:n])
				if e != nil {
					t.Fatal(e)
				}
				r, ok := m.(*sip.Request)
				if !ok {
					continue
				}
				t.Log(r.Method, r.Recipient.Addr(), n)
				if r.Method == sip.REGISTER || r.Method == sip.INVITE {
					header := "Authorization"
					code := 401
					if r.Method == sip.INVITE {
						header = "Proxy-Authorization"
						code = 407
					}
					if r.Contact().Address.Port != source.Port {
						t.Fatal("wrong contact", r.Contact(), source)
					}
					h := r.GetHeader(header)
					if h == nil {
						send(r, code, nil)
						continue
					}
					cred, e := digest.ParseCredentials(h.Value())
					if e != nil {
						t.Fatal(e)
					}
					ch, _ := digest.ParseChallenge(challenge)
					expected, e := digest.Digest(ch, digest.Options{Method: r.Method.String(), URI: r.Recipient.Addr(), Username: cfg.Login, Password: cfg.Password, Cnonce: cred.Cnonce, Count: cred.Nc})
					if e != nil || cred.Response != expected.Response {
						t.Fatal("auth mismatch", e)
					}
				}
				switch r.Method {
				case sip.REGISTER:
					if r.GetHeader("Expires").Value() == "0" {
						unreg = true
						if r.CSeq().SeqNo <= sequence {
							t.Fatal("bad cseq")
						}
					} else {
						registered = true
						sequence = r.CSeq().SeqNo
					}
					send(r, 200, nil)
				case sip.INVITE:
					if r.Recipient.User != "79000000000" {
						t.Fatal("dialed unexpected number")
					}
					invite = r
					if mode == "forbidden" {
						send(r, 403, nil)
						continue
					}
					if mode == "early" {
						send(r, 100, nil)
						send(r, 183, nil)
					}
					if mode == "busy" || mode == "long" {
						send(r, 486, nil)
						continue
					}
					send(r, 180, nil)
					if mode == "cancel" {
						continue
					}
					peer, _, e = answer(r.Body())
					if e != nil {
						t.Fatal(e)
					}
					send(r, 200, offer("127.0.0.1", audio.LocalAddr().(*net.UDPAddr).Port))
					answered = true
				case sip.ACK:
					if answered {
						ack = true
					}
				case sip.BYE:
					bye = true
					send(r, 200, nil)
				case sip.CANCEL:
					canceled = true
					send(r, 200, nil)
					send(invite, 487, nil)
				}
			}
			t.Fatal("timeout")
		})
	}
}
