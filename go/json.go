// JSON Parser & Serializer Benchmark
// Exercises large JSON parse/stringify (parse_giant / stringify_giant),
// escape-heavy string parsing, and <16B short-key small-object parsing using encoding/json.
package main

import (
	"encoding/json"
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"
)

func buildGiantJSON(records int) []byte {
	var sb strings.Builder
	sb.Grow(records * 128)
	var numBuf [32]byte
	sb.WriteByte('[')
	for i := 0; i < records; i++ {
		if i > 0 {
			sb.WriteByte(',')
		}
		sb.WriteString(`{"id":`)
		sb.Write(strconv.AppendInt(numBuf[:0], int64(i), 10))
		sb.WriteString(`,"name":"user_`)
		sb.Write(strconv.AppendInt(numBuf[:0], int64(i), 10))
		sb.WriteString(`","active":`)
		if (i & 1) == 0 {
			sb.WriteString("true")
		} else {
			sb.WriteString("false")
		}
		sb.WriteString(`,"score":`)
		sb.Write(strconv.AppendInt(numBuf[:0], int64(i*3+7), 10))
		sb.WriteString(`,"tags":["t0","t1","t2"],"meta":{"region":"us-east","tier":`)
		sb.Write(strconv.AppendInt(numBuf[:0], int64(i&3), 10))
		sb.WriteString("}}")
	}
	sb.WriteByte(']')
	return []byte(sb.String())
}

func buildEscapedJSON(records int) []byte {
	var sb strings.Builder
	sb.Grow(records * 128)
	var numBuf [32]byte
	sb.WriteByte('[')
	for i := 0; i < records; i++ {
		if i > 0 {
			sb.WriteByte(',')
		}
		sb.WriteString(`{"k":`)
		sb.Write(strconv.AppendInt(numBuf[:0], int64(i), 10))
		sb.WriteString(`,"msg":"line1\n\t\"quoted\"\\slash\/path\u4e16\u754c\u001f_`)
		sb.Write(strconv.AppendInt(numBuf[:0], int64(i), 10))
		sb.WriteString(`"}`)
	}
	sb.WriteByte(']')
	return []byte(sb.String())
}

func buildShortKeyBatch(records int) []byte {
	var sb strings.Builder
	sb.Grow(records * 64)
	var numBuf [32]byte
	sb.WriteByte('[')
	for i := 0; i < records; i++ {
		if i > 0 {
			sb.WriteByte(',')
		}
		sb.WriteString(`{"id":`)
		sb.Write(strconv.AppendInt(numBuf[:0], int64(i), 10))
		sb.WriteString(`,"x":`)
		sb.Write(strconv.AppendInt(numBuf[:0], int64(i*2), 10))
		sb.WriteString(`,"y":`)
		sb.Write(strconv.AppendInt(numBuf[:0], int64(i*3), 10))
		sb.WriteString(`,"ok":true,"t":"ab"}`)
	}
	sb.WriteByte(']')
	return []byte(sb.String())
}

func benchParseAndStringifyGiant(giantJSON []byte, rounds int) (int64, int64, int64, int64) {
	var parsedCount int64
	var lastDoc any
	tParse0 := time.Now()
	for r := 0; r < rounds; r++ {
		var v any
		if err := json.Unmarshal(giantJSON, &v); err != nil {
			return -1, 0, 0, 0
		}
		arr, ok := v.([]any)
		if !ok {
			return -1, 0, 0, 0
		}
		parsedCount += int64(len(arr))
		lastDoc = v
	}
	parseMs := time.Since(tParse0).Milliseconds()

	var outLenSum int64
	tStr0 := time.Now()
	for r := 0; r < rounds; r++ {
		out, err := json.Marshal(lastDoc)
		if err != nil {
			return -1, 0, 0, 0
		}
		outLenSum += int64(len(out))
	}
	stringifyMs := time.Since(tStr0).Milliseconds()
	return parsedCount, outLenSum, parseMs, stringifyMs
}

func benchParseEscaped(escJSON []byte, rounds int) (int64, int64) {
	t0 := time.Now()
	var msgLenSum int64
	for r := 0; r < rounds; r++ {
		var v any
		if err := json.Unmarshal(escJSON, &v); err != nil {
			return -1, 0
		}
		arr, ok := v.([]any)
		if !ok {
			return -1, 0
		}
		for _, item := range arr {
			if obj, ok := item.(map[string]any); ok {
				if msg, ok := obj["msg"].(string); ok {
					msgLenSum += int64(len(msg))
				}
			}
		}
	}
	ms := time.Since(t0).Milliseconds()
	return msgLenSum, ms
}

func benchShortKeyObjects(batchJSON []byte, singleRounds int) (int64, int64) {
	smallSamples := [4][]byte{
		[]byte(`{"id":1,"x":2,"y":3,"ok":true,"t":"a"}`),
		[]byte(`{"id":2,"x":4,"y":6,"ok":false,"t":"bc"}`),
		[]byte(`{"id":3,"x":6,"y":9,"ok":true,"t":"def"}`),
		[]byte(`{"id":4,"x":8,"y":12,"ok":false,"t":"gh"}`),
	}
	t0 := time.Now()
	var sum int64
	var batchVal any
	if err := json.Unmarshal(batchJSON, &batchVal); err != nil {
		return -1, 0
	}
	arr, ok := batchVal.([]any)
	if !ok {
		return -1, 0
	}
	for _, item := range arr {
		if obj, ok := item.(map[string]any); ok {
			if x, ok := obj["x"].(float64); ok {
				sum += int64(x)
			}
			if y, ok := obj["y"].(float64); ok {
				sum += int64(y)
			}
		}
	}
	for r := 0; r < singleRounds; r++ {
		var v any
		if err := json.Unmarshal(smallSamples[r&3], &v); err != nil {
			return -1, 0
		}
		if obj, ok := v.(map[string]any); ok {
			if id, ok := obj["id"].(float64); ok {
				sum += int64(id)
			}
			if x, ok := obj["x"].(float64); ok {
				sum += int64(x)
			}
		}
	}
	ms := time.Since(t0).Milliseconds()
	return sum, ms
}

func main() {
	giantJSON := buildGiantJSON(2000)
	escJSON := buildEscapedJSON(2000)
	shortBatchJSON := buildShortKeyBatch(10000)

	t0 := time.Now()
	giantCount, giantOutLen, parseGiantMs, stringifyGiantMs := benchParseAndStringifyGiant(giantJSON, 5)
	escLenSum, parseEscMs := benchParseEscaped(escJSON, 5)
	shortSum, shortKeysMs := benchShortKeyObjects(shortBatchJSON, 20000)
	elapsedMs := time.Since(t0).Milliseconds()

	checksum := giantCount ^ giantOutLen ^ (escLenSum * 13) ^ (shortSum * 7)
	fmt.Printf(
		"json parse_giant_ms=%d stringify_giant_ms=%d parse_esc_ms=%d short_keys_ms=%d checksum=%d\n",
		parseGiantMs, stringifyGiantMs, parseEscMs, shortKeysMs, checksum,
	)
	fmt.Printf("elapsed_ms=%d\n", elapsedMs)

	if giantCount != 10000 || checksum != 1745113832 {
		os.Exit(1)
	}
}
