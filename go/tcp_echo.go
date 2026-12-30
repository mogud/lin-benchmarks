package main

import (
	"fmt"
	"io"
	"net"
	"os"
	"time"
)

const messages = 20000
const msgSize = 1024

func sumBytes(b []byte) int64 {
	var s int64
	for _, v := range b {
		s += int64(v)
	}
	return s
}

func main() {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		os.Exit(1)
	}
	defer ln.Close()
	done := make(chan int64, 1)
	go func() {
		conn, err := ln.Accept()
		if err != nil {
			done <- -1
			return
		}
		defer conn.Close()
		if tc, ok := conn.(*net.TCPConn); ok {
			_ = tc.SetNoDelay(true)
		}
		buf := make([]byte, 4096)
		var echoed int64
		for {
			n, err := conn.Read(buf)
			if n > 0 {
				if _, werr := conn.Write(buf[:n]); werr != nil {
					done <- -3
					return
				}
				echoed += int64(n)
			}
			if err == io.EOF {
				break
			}
			if err != nil {
				done <- -2
				return
			}
		}
		done <- echoed
	}()

	conn, err := net.Dial("tcp", ln.Addr().String())
	if err != nil {
		os.Exit(1)
	}
	if tc, ok := conn.(*net.TCPConn); ok {
		_ = tc.SetNoDelay(true)
	}
	sendBuf := make([]byte, msgSize)
	var baseSum int64
	for j := 0; j < msgSize; j++ {
		b := byte((j*13 + 7) & 255)
		sendBuf[j] = b
		baseSum += int64(b)
	}
	baseHead := int64(sendBuf[0]) + int64(sendBuf[1])
	recvBuf := make([]byte, msgSize)

	t0 := time.Now()
	var totalBytes, sendSum, recvSum int64
	for i := 0; i < messages; i++ {
		b0 := byte(i & 255)
		b1 := byte((i >> 8) & 255)
		sendBuf[0] = b0
		sendBuf[1] = b1
		sendSum += baseSum - baseHead + int64(b0) + int64(b1)
		if _, err := conn.Write(sendBuf); err != nil {
			os.Exit(1)
		}
		if _, err := io.ReadFull(conn, recvBuf); err != nil {
			os.Exit(1)
		}
		if recvBuf[0] != b0 || recvBuf[1] != b1 {
			os.Exit(1)
		}
		totalBytes += int64(len(recvBuf))
		recvSum += sumBytes(recvBuf)
	}
	elapsedNs := time.Since(t0).Nanoseconds()
	elapsedMs := elapsedNs / 1000000
	conn.Close()
	srvBytes := <-done
	fmt.Printf("tcp_echo total_bytes=%d server_bytes=%d checksum=%d\nelapsed_ms=%d\n", totalBytes, srvBytes, recvSum, elapsedMs)
	if totalBytes != messages*msgSize || srvBytes != messages*msgSize || sendSum != 2613977680 || recvSum != 2613977680 {
		os.Exit(1)
	}
}
