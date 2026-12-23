package main

import (
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"math/rand/v2"
	"net"
	"strings"
	"time"

	"github.com/pion/rtp"
	"github.com/pion/sdp/v3"
	"github.com/zaf/g711"
)

func offer(ip string, port int) []byte {
	return []byte(fmt.Sprintf("v=0\r\no=- %d 1 IN IP4 %s\r\ns=Neva\r\nc=IN IP4 %s\r\nt=0 0\r\nm=audio %d RTP/AVP 8 0\r\na=rtpmap:8 PCMA/8000\r\na=rtpmap:0 PCMU/8000\r\na=ptime:20\r\na=sendrecv\r\n", time.Now().UnixNano(), ip, ip, port))
}
func answer(data []byte) (*net.UDPAddr, byte, error) {
	var s sdp.SessionDescription
	if err := s.Unmarshal(data); err != nil {
		return nil, 0, errors.New("АТС не прислала корректное описание звука (SDP).")
	}
	for _, m := range s.MediaDescriptions {
		if m.MediaName.Media != "audio" || strings.Join(m.MediaName.Protos, "/") != "RTP/AVP" {
			continue
		}
		ci := m.ConnectionInformation
		if ci == nil {
			ci = s.ConnectionInformation
		}
		if ci == nil || ci.Address == nil {
			continue
		}
		ip := net.ParseIP(ci.Address.Address).To4()
		p := m.MediaName.Port.Value
		if ip == nil || ip.IsUnspecified() || ip.IsMulticast() || p < 1 || p > 65535 {
			continue
		}
		for _, f := range m.MediaName.Formats {
			if f == "8" || f == "0" {
				return &net.UDPAddr{IP: ip, Port: p}, f[0] - '0', nil
			}
		}
	}
	return nil, 0, errors.New("Для разговора нужен RTP/AVP G.711 (PCMA или PCMU), IPv4.")
}

type media struct {
	socket *net.UDPConn
	peer   *net.UDPAddr
	pt     byte
	header [12]byte
	stamp  uint32
	seq    uint16
	frames chan []int16
}

func newMedia(s *net.UDPConn, a *net.UDPAddr, pt byte) *media {
	m := &media{socket: s, peer: a, pt: pt, frames: make(chan []int16, 24), stamp: rand.Uint32(), seq: uint16(rand.Uint32())}
	m.header[0] = 0x80
	m.header[1] = pt
	binary.BigEndian.PutUint32(m.header[8:], rand.Uint32())
	return m
}
func (m *media) read(ctx context.Context) {
	var b [2048]byte
	var last uint16
	var stream uint32
	for ctx.Err() == nil {
		n, src, e := m.socket.ReadFromUDP(b[:])
		if e != nil {
			return
		}
		if !src.IP.Equal(m.peer.IP) {
			continue
		}
		var pkt rtp.Packet
		if e = pkt.Unmarshal(b[:n]); e != nil || pkt.Version != 2 || (pkt.PayloadType != 0 && pkt.PayloadType != 8) || len(pkt.Payload) == 0 || len(pkt.Payload) > 1600 {
			continue
		}
		if stream == pkt.SSRC && int16(pkt.SequenceNumber-last) <= 0 && stream != 0 {
			continue
		}
		stream = pkt.SSRC
		last = pkt.SequenceNumber
		decode := g711.DecodeAlawFrame
		if pkt.PayloadType == 0 {
			decode = g711.DecodeUlawFrame
		}
		frame := make([]int16, len(pkt.Payload))
		for i, x := range pkt.Payload {
			frame[i] = decode(x)
		}
		select {
		case m.frames <- frame:
		default:
		}
	}
}
func (m *media) send(payload []byte, first bool) error {
	var buf [172]byte
	copy(buf[:], m.header[:])
	if first {
		buf[1] |= 0x80
	}
	binary.BigEndian.PutUint16(buf[2:], m.seq)
	binary.BigEndian.PutUint32(buf[4:], m.stamp)
	m.seq++
	m.stamp += 160
	copy(buf[12:], payload)
	_, err := m.socket.WriteToUDP(buf[:], m.peer)
	return err
}
func (m *media) run(ctx context.Context, clips map[string][]byte, rules Rules, event update) (out outcome) {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	go m.read(ctx)
	tick := time.NewTicker(20 * time.Millisecond)
	defer tick.Stop()
	encode := g711.EncodeAlaw
	if m.pt == 0 {
		encode = g711.EncodeUlaw
	}
	quiet := encode(make([]byte, 320))
	init := Flow{Region: region(rules.City)}
	if rules.Script == "home" {
		init.Object = "Дом"
	}
	if rules.Script == "retail" {
		init.Object = "Бизнес"
	}
	if len(clips) == 1 {
		rules.Script = "hello"
	}
	f, st, live := rules.respond(init, "")
	defer func() {
		if f.Agreed && out.Status != "Не звонить" && out.Status != "Отказ" && out.Status != "Клиент свяжется сам" {
			out.Status = "Нужен звонок"
		}
		if f.Business {
			out.Detail = strings.Trim(strings.Join([]string{out.Detail, f.summary()}, " · "), " ·")
		} else if out.Status == "Нужен звонок" {
			notes := append([]string{}, f.Topics...)
			if f.When != "" {
				notes = append(notes, "Время со слов клиента — "+f.When)
			} else if f.Later {
				notes = append(notes, "Перезвонить позже")
			}
			out.Detail = strings.Join(notes, " · ")
		}
	}()
	for {
		out.Object = f.Object
		if st.ID == "hello" && len(clips) == 1 {
			st.End = "Приветствие передано"
		}
		if st.End != "" {
			out.Status = st.End
			if f.Later && st.ID == "lead" {
				out.Detail = "Перезвонить позже"
			}
		}
		data := clips[st.ID]
		if live != nil {
			data = live.Audio
		}
		if f.Part != "" {
			event("Говорит бот", step(f.Part).Title)
			data = append(append(append([]byte{}, clips[f.Part]...), make([]byte, 1920)...), data...)
		}
		event("Говорит бот", st.Title)
		if len(data) == 0 {
			return outcome{Status: "Ошибка", Detail: "Нет записи «" + st.Title + "»."}
		}
		leading := 0
		if st.ID == "hello" || st.ID == "director" {
			leading = 320 * 7
		}
		trailing := 0
		if st.End != "" {
			trailing = 320 * 10
		}
		aligned := make([]byte, leading+(len(data)+319)/320*320+trailing)
		copy(aligned[leading:], data)
		audio := encode(aligned)
		for i := 0; i < len(audio); i += 160 {
			select {
			case <-ctx.Done():
				return out
			case <-tick.C:
			}
			if e := m.send(audio[i:i+160], i == 0); e != nil {
				if out.Status == "" {
					out.Status = "Ошибка звука"
				}
				return out
			}
		}
		if st.End != "" {
			return out
		}
		// Ignore echo and speech captured while the prompt was playing.
		for n := len(m.frames); n > 0; n-- {
			<-m.frames
		}
		if st.ID == "hold" {
			event("Ожидает руководителя", "")
		} else {
			event("Слушает клиента", "")
		}
		text, got, e := m.listen(ctx, tick.C, quiet, st.ID == "hold", rules.Delay)
		if ctx.Err() != nil {
			return out
		}
		if e != nil {
			return outcome{Status: "Ошибка", Detail: e.Error()}
		}
		if !got {
			return outcome{Status: "Нет звука", Detail: "Нет входящих RTP-пакетов. Проверьте NAT и брандмауэр."}
		}
		if text == "" {
			event("Ответ", "Тишина или неразборчивая речь")
		} else {
			event("Ответ", text)
		}
		if strings.Contains(text, "автоответчик") || strings.Contains(text, "после сигнала") || strings.Contains(norm(text), "вас приветствует голосовой помощник") || strings.Contains(text, "абонент недоступен") {
			return outcome{Status: "Возможен автоответчик"}
		}
		f, st, live = rules.respond(f, text)
		if live != nil && len(live.Audio) == 0 {
			return outcome{Status: "Ошибка", Detail: "Не удалось озвучить подготовленный ответ. Сократите текст или проверьте модель."}
		}
	}
}
func (m *media) listen(ctx context.Context, ticks <-chan time.Time, quiet []byte, transfer bool, delay int) (string, bool, error) {
	dec, e := openDecoder()
	if e != nil {
		return "", false, e
	}
	defer dec.close()
	if delay < 150 {
		delay = 350
	}

	extended := false
	var greeting string
	var voiceAt time.Time
	voiced := 0
	done := func(a string) (string, bool, error) {
		if a == "" {
			a = greeting
		}
		return strings.TrimSpace(a), true, dec.err
	}
	wait := 14 * time.Second
	if transfer {
		wait = 45 * time.Second
	}
	limit := time.NewTimer(wait)
	defer limit.Stop()
	got := false
	for {
		select {
		case <-ctx.Done():
			return "", got, ctx.Err()
		case <-limit.C:
			if !got {
				return "", false, nil
			}
			return done(dec.finish())
		case frame := <-m.frames:
			got = true
			var power int64
			for _, x := range frame {
				power += int64(x) * int64(x)
			}
			if power > int64(len(frame))*300*300 {
				voiced += len(frame)
				voiceAt = time.Now()
			}
			if _, err := dec.feed(frame); err != nil {
				return "", got, err
			}
		case <-ticks:
			if m.send(quiet, false) != nil {
				return "", got, errors.New("Не удалось передать звук по RTP.")
			}
			if voiced >= 480 && time.Since(voiceAt) >= time.Duration(delay)*time.Millisecond {
				if !extended {
					a := dec.finish()
					intro := func(s string) bool {
						return s == "извините" || s == "алло" || s == "здравствуйте" || s == "простите" || s == "добрый день"
					}
					if !transfer && intro(norm(a)) && len(strings.Fields(a)) <= 2 {
						extended = true
						greeting = a
						voiceAt = time.Now()
						continue
					}
					return done(a)
				}
				return done(dec.finish())
			}
		}
	}
}
