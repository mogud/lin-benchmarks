package main

import (
	"fmt"
	"os"
	"time"
)

type ChurnObj struct {
	id, tag, x, y int64
}

var globalRing []*ChurnObj

func runChurn(count int64) int64 {
	ring := make([]*ChurnObj, 64)
	globalRing = ring
	var checksum int64
	for i := int64(0); i < count; i++ {
		obj := &ChurnObj{
			id:  i,
			tag: (i & 255) + 1,
			x:   (i*7 + 13) & 1023,
			y:   (i*11 + 5) & 511,
		}
		slot := i & 63
		if prev := ring[slot]; prev != nil {
			checksum += prev.id + prev.tag + prev.x + prev.y
		}
		ring[slot] = obj
	}
	for _, rem := range ring {
		if rem != nil {
			checksum += rem.id + rem.tag + rem.x + rem.y
		}
	}
	return checksum
}

func main() {
	t0 := time.Now()
	checksum := runChurn(2000000)
	elapsedMs := time.Since(t0).Milliseconds()
	fmt.Printf("gc_churn checksum=%d\nelapsed_ms=%d\n", checksum, elapsedMs)
	if checksum != 2001789982848 {
		os.Exit(1)
	}
}
