// map[string]int64 & String Benchmark
// Exercises bulk insert/lookup, short-key lookup, int-to-string conversion,
// short string concatenation, and strings.Builder throughput.
package main

import (
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"
)

func benchMapBulk(n, misses int64) (int64, int64, int64) {
	t0 := time.Now()
	m := make(map[string]int64)
	for i := int64(0); i < n; i++ {
		k := "k_" + strconv.FormatInt(i, 10)
		m[k] = i*3 + 1
	}
	var sum int64
	for i := int64(0); i < n; i++ {
		k := "k_" + strconv.FormatInt(i, 10)
		sum += m[k]
	}
	var missCount int64
	for i := int64(0); i < misses; i++ {
		k := "m_" + strconv.FormatInt(i, 10)
		if _, ok := m[k]; !ok {
			missCount++
		}
	}
	ms := time.Since(t0).Milliseconds()
	return sum, missCount, ms
}

func benchShortKeyLookup(iters int64) (int64, int64) {
	keys := make([]string, 0, 64)
	m := make(map[string]int64, 128)
	for i := int64(0); i < 64; i++ {
		k := "s" + strconv.FormatInt(i, 10)
		keys = append(keys, k)
		m[k] = i
	}
	t0 := time.Now()
	var sum int64
	for i := int64(0); i < iters; i++ {
		k := keys[i&63]
		sum += m[k]
	}
	ms := time.Since(t0).Milliseconds()
	return sum, ms
}

func benchStringBuild(concatIters, sbBatches int64) (int64, int64, int64) {
	t0 := time.Now()
	var concatLen int64
	for i := int64(0); i < concatIters; i++ {
		s := "id=" + strconv.FormatInt(i, 10) + ":ok"
		concatLen += int64(len(s))
	}

	var sbChecksum int64
	var numBuf [32]byte
	for b := int64(0); b < sbBatches; b++ {
		var sb strings.Builder
		sb.Grow(1024)
		for j := int64(0); j < 50; j++ {
			sb.WriteString("k")
			sb.Write(strconv.AppendInt(numBuf[:0], j, 10))
			sb.WriteString("=")
			sb.Write(strconv.AppendInt(numBuf[:0], j*2+b, 10))
			sb.WriteString(";")
		}
		built := sb.String()
		sbChecksum += int64(len(built)) + int64(built[0]) + int64(built[len(built)-1])
	}
	ms := time.Since(t0).Milliseconds()
	return concatLen, sbChecksum, ms
}

func main() {
	t0 := time.Now()
	const (
		nBulk   int64 = 200000
		nMiss   int64 = 50000
		nShort  int64 = 500000
		nConcat int64 = 100000
		nSb     int64 = 2000
	)

	bulkSum, missCount, bulkMs := benchMapBulk(nBulk, nMiss)
	shortSum, shortMs := benchShortKeyLookup(nShort)
	concatLen, sbChecksum, strMs := benchStringBuild(nConcat, nSb)
	elapsedMs := time.Since(t0).Milliseconds()

	const (
		expectedBulkSum   int64 = 59999900000
		expectedShortSum  int64 = 15749488
		expectedConcatLen int64 = 1088890
	)
	checksum := bulkSum ^ (missCount * 131) ^ (shortSum * 17) ^ (concatLen * 31) ^ sbChecksum

	fmt.Printf("map_str bulk_ms=%d short_ms=%d str_ms=%d checksum=%d\n", bulkMs, shortMs, strMs, checksum)
	fmt.Printf("elapsed_ms=%d\n", elapsedMs)

	if bulkSum != expectedBulkSum || missCount != nMiss || shortSum != expectedShortSum ||
		concatLen != expectedConcatLen || sbChecksum <= 0 {
		os.Exit(1)
	}
}
