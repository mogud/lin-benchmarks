package main

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
	"time"
)

const chunkSize = 65536
const numChunks = 1024

func sumBytes(b []byte) int64 {
	var s int64
	for _, v := range b {
		s += int64(v)
	}
	return s
}

func main() {
	fp := filepath.Join(os.TempDir(), fmt.Sprintf("go_bench_file_io_%d.bin", time.Now().UnixNano()))
	defer os.Remove(fp)

	tTotal := time.Now()
	tW := time.Now()
	f, err := os.Create(fp)
	if err != nil {
		os.Exit(1)
	}
	buf := make([]byte, chunkSize)
	var baseSum int64
	for j := 0; j < chunkSize; j++ {
		b := byte((j*31 + 17) & 255)
		buf[j] = b
		baseSum += int64(b)
	}
	baseHead := int64(buf[0]) + int64(buf[1])
	var wSum int64
	for c := 0; c < numChunks; c++ {
		b0 := byte(c & 255)
		b1 := byte((c >> 8) & 255)
		buf[0] = b0
		buf[1] = b1
		if _, err := f.Write(buf); err != nil {
			os.Exit(1)
		}
		wSum += baseSum - baseHead + int64(b0) + int64(b1)
	}
	f.Close()
	writeMs := time.Since(tW).Milliseconds()

	tR := time.Now()
	rf, err := os.Open(fp)
	if err != nil {
		os.Exit(1)
	}
	rbuf := make([]byte, chunkSize)
	var totalRead, rSum int64
	for {
		n, err := rf.Read(rbuf)
		if n > 0 {
			totalRead += int64(n)
			rSum += sumBytes(rbuf[:n])
		}
		if err == io.EOF {
			break
		}
		if err != nil {
			os.Exit(1)
		}
	}
	rf.Close()
	readMs := time.Since(tR).Milliseconds()
	elapsedMs := time.Since(tTotal).Milliseconds()
	fmt.Printf("file_io bytes=%d write_ms=%d read_ms=%d write_checksum=%d read_checksum=%d\nelapsed_ms=%d\n", totalRead, writeMs, readMs, wSum, rSum, elapsedMs)
	if totalRead != chunkSize*numChunks || wSum != 8556445696 || rSum != wSum {
		os.Exit(1)
	}
}
