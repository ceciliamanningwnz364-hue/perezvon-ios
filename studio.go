package main

import (
	"encoding/binary"
	"math"
)

// The preset selects starting values. The user can fine-tune each parameter.
type Delivery struct {
	Style                       string
	Pitch, Pause, Volume, Speed int
}

func (d Delivery) valid() bool {
	return len(d.Style) <= 32 && d.Pitch >= -4 && d.Pitch <= 4 && d.Pause >= 60 && d.Pause <= 165 && d.Volume >= 50 && d.Volume <= 140 && d.Speed >= 85 && d.Speed <= 120
}
func (b *Book) delivery() Delivery {
	d := b.Delivery
	if !d.valid() {
		d = Delivery{"natural", 0, 100, 100, 100}
	}
	d.Speed = b.settings().Speed
	if !d.valid() {
		d.Speed = 100
	}
	return d
}

// Overlap similar waveform sections so pitch and duration can be adjusted independently.
func stretch(x []float64, length int) []float64 {
	const hop = 160
	if len(x) < 3*hop || length < 3*hop || len(x) == length {
		return x
	}
	y := make([]float64, length)
	copy(y, x[:hop*2])
	for i := hop; i+hop < length; i += hop {
		at := min(i*len(x)/length, len(x)-2*hop)
		best, score := at, math.Inf(1)
		for j := max(0, at-60); j <= min(len(x)-2*hop, at+60); j += 2 {
			var s float64
			for k := 0; k < hop; k += 4 {
				delta := x[j+k] - y[i+k]
				s += delta * delta
			}
			if s < score {
				best, score = j, s
			}
		}
		for k := 0; k < hop; k++ {
			y[i+k] += (x[best+k] - y[i+k]) * float64(k) / hop
		}
		copy(y[i+hop:], x[best+hop:best+2*hop])
	}
	return y
}
func (d Delivery) apply(raw []byte) []byte {
	if !d.valid() || len(raw) < 1600 || d.Pause == 100 && d.Volume == 100 && d.Speed == 100 && d.Pitch == 0 {
		return raw
	}
	n := len(raw) / 2
	x := make([]float64, n)
	for i := range x {
		x[i] = float64(int16(binary.LittleEndian.Uint16(raw[i*2:])))
	}
	if d.Pause != 100 {
		y := make([]float64, 0, n)
		for i := 0; i < n; {
			if math.Abs(x[i]) > 170 {
				y = append(y, x[i])
				i++
				continue
			}
			j := i + 1
			for j < n && math.Abs(x[j]) <= 170 {
				j++
			}
			if j-i >= 800 && i > 0 && j < n {
				y = append(y, x[i:i+160]...)
				y = append(y, make([]float64, (j-i)*d.Pause/100-320)...)
				y = append(y, x[j-160:j]...)
			} else {
				y = append(y, x[i:j]...)
			}
			i = j
		}
		x = y
	}
	length := len(x) * 100 / d.Speed
	if d.Pitch != 0 {
		ratio := math.Exp2(float64(d.Pitch) / 12)
		z := make([]float64, int(float64(len(x))/ratio))
		for i := range z {
			p := float64(i) * ratio
			j := int(p)
			z[i] = x[j] + (x[min(j+1, len(x)-1)]-x[j])*(p-float64(j))
		}
		x = z
	}
	x = stretch(x, length)
	out := make([]byte, len(x)*2)
	for i, v := range x {
		v *= float64(d.Volume) / 100
		if math.Abs(v) > 29000 {
			v = math.Copysign(29000+3600*math.Tanh((math.Abs(v)-29000)/3600), v)
		}
		binary.LittleEndian.PutUint16(out[2*i:], uint16(int16(v)))
	}
	return out
}
