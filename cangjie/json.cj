// JSON Parser & Serializer Benchmark
// 1:1 equivalent to lin/json.lin.
// Note: Cangjie 1.2.1 base SDK (`std.*`) does not bundle `stdx.encoding.json`,
// so this benchmark uses a self-contained pure-Cangjie RFC 8259 dynamic DOM
// parser & serializer backed by `std.collection.{ArrayList, HashMap}` and `StringBuilder`.
import std.collection.*
import std.time.*

enum JsonValue {
    | JNull
    | JBool(Bool)
    | JInt(Int64)
    | JFloat(Float64)
    | JStr(String)
    | JArr(ArrayList<JsonValue>)
    | JObj(HashMap<String, JsonValue>)
}

class JsonParser {
    let data: Array<UInt8>
    let len: Int64
    var pos: Int64 = 0

    init(s: String) {
        this.data = s.toArray()
        this.len = this.data.size
    }

    func skipWs(): Unit {
        while (pos < len) {
            let b = data[pos]
            if (b == 32u8 || b == 9u8 || b == 10u8 || b == 13u8) {
                pos += 1
            } else {
                break
            }
        }
    }

    func parse(): ?JsonValue {
        skipWs()
        let v = parseValue()
        skipWs()
        if (pos != len) {
            return None
        }
        return v
    }

    func parseValue(): ?JsonValue {
        skipWs()
        if (pos >= len) {
            return None
        }
        let b = data[pos]
        if (b == 123u8) { // '{'
            return parseObject()
        }
        if (b == 91u8) { // '['
            return parseArray()
        }
        if (b == 34u8) { // '"'
            match (parseString()) {
                case Some(s) => return Some(JStr(s))
                case None => return None
            }
        }
        if (b == 116u8) { // 't'
            if (pos + 4 <= len && data[pos + 1] == 114u8 && data[pos + 2] == 117u8 && data[pos + 3] == 101u8) {
                pos += 4
                return Some(JBool(true))
            }
            return None
        }
        if (b == 102u8) { // 'f'
            if (pos + 5 <= len && data[pos + 1] == 97u8 && data[pos + 2] == 108u8 &&
                    data[pos + 3] == 115u8 && data[pos + 4] == 101u8) {
                pos += 5
                return Some(JBool(false))
            }
            return None
        }
        if (b == 110u8) { // 'n'
            if (pos + 4 <= len && data[pos + 1] == 117u8 && data[pos + 2] == 108u8 && data[pos + 3] == 108u8) {
                pos += 4
                return Some(JNull)
            }
            return None
        }
        if (b == 45u8 || (b >= 48u8 && b <= 57u8)) {
            return parseNumber()
        }
        return None
    }

    func parseArray(): ?JsonValue {
        pos += 1 // '['
        let arr = ArrayList<JsonValue>()
        skipWs()
        if (pos < len && data[pos] == 93u8) { // ']'
            pos += 1
            return Some(JArr(arr))
        }
        while (true) {
            match (parseValue()) {
                case Some(v) => arr.add(v)
                case None => return None
            }
            skipWs()
            if (pos >= len) {
                return None
            }
            let b = data[pos]
            if (b == 44u8) { // ','
                pos += 1
            } else if (b == 93u8) { // ']'
                pos += 1
                return Some(JArr(arr))
            } else {
                return None
            }
        }
        return None
    }

    func parseObject(): ?JsonValue {
        pos += 1 // '{'
        let obj = HashMap<String, JsonValue>()
        skipWs()
        if (pos < len && data[pos] == 125u8) { // '}'
            pos += 1
            return Some(JObj(obj))
        }
        while (true) {
            skipWs()
            if (pos >= len || data[pos] != 34u8) {
                return None
            }
            let key = match (parseString()) {
                case Some(k) => k
                case None => return None
            }
            skipWs()
            if (pos >= len || data[pos] != 58u8) { // ':'
                return None
            }
            pos += 1
            match (parseValue()) {
                case Some(v) => obj.add(key, v)
                case None => return None
            }
            skipWs()
            if (pos >= len) {
                return None
            }
            let b = data[pos]
            if (b == 44u8) { // ','
                pos += 1
            } else if (b == 125u8) { // '}'
                pos += 1
                return Some(JObj(obj))
            } else {
                return None
            }
        }
        return None
    }

    func hexDigit(b: UInt8): Int64 {
        if (b >= 48u8 && b <= 57u8) {
            return Int64(b - 48u8)
        }
        if (b >= 97u8 && b <= 102u8) {
            return Int64(b - 97u8) + 10
        }
        if (b >= 65u8 && b <= 70u8) {
            return Int64(b - 65u8) + 10
        }
        return -1
    }

    func parseHex4(): Int64 {
        if (pos + 4 > len) {
            return -1
        }
        let d0 = hexDigit(data[pos])
        let d1 = hexDigit(data[pos + 1])
        let d2 = hexDigit(data[pos + 2])
        let d3 = hexDigit(data[pos + 3])
        if (d0 < 0 || d1 < 0 || d2 < 0 || d3 < 0) {
            return -1
        }
        pos += 4
        return (d0 << 12) | (d1 << 8) | (d2 << 4) | d3
    }

    func pushUtf8(out: ArrayList<UInt8>, cp: Int64): Unit {
        if (cp <= 0x7F) {
            out.add(UInt8(cp))
        } else if (cp <= 0x7FF) {
            out.add(UInt8(0xC0 | (cp >> 6)))
            out.add(UInt8(0x80 | (cp & 0x3F)))
        } else if (cp <= 0xFFFF) {
            out.add(UInt8(0xE0 | (cp >> 12)))
            out.add(UInt8(0x80 | ((cp >> 6) & 0x3F)))
            out.add(UInt8(0x80 | (cp & 0x3F)))
        } else {
            out.add(UInt8(0xF0 | (cp >> 18)))
            out.add(UInt8(0x80 | ((cp >> 12) & 0x3F)))
            out.add(UInt8(0x80 | ((cp >> 6) & 0x3F)))
            out.add(UInt8(0x80 | (cp & 0x3F)))
        }
    }

    func parseString(): ?String {
        pos += 1 // '"'
        let start = pos
        while (pos < len) {
            let b = data[pos]
            if (b == 34u8) { // fast path: no escapes
                let s = String.fromUtf8(data[start..pos])
                pos += 1
                return Some(s)
            }
            if (b == 92u8) { // '\\'
                break
            }
            if (b < 32u8) {
                return None
            }
            pos += 1
        }
        if (pos >= len) {
            return None
        }
        // Slow path with escape sequences
        let out = ArrayList<UInt8>(64)
        var k = start
        while (k < pos) {
            out.add(data[k])
            k += 1
        }
        while (pos < len) {
            let b = data[pos]
            if (b == 34u8) {
                pos += 1
                return Some(String.fromUtf8(out.toArray()))
            }
            if (b == 92u8) {
                pos += 1
                if (pos >= len) {
                    return None
                }
                let esc = data[pos]
                pos += 1
                if (esc == 34u8) {
                    out.add(34u8)
                } else if (esc == 92u8) {
                    out.add(92u8)
                } else if (esc == 47u8) {
                    out.add(47u8)
                } else if (esc == 98u8) { // 'b'
                    out.add(8u8)
                } else if (esc == 102u8) { // 'f'
                    out.add(12u8)
                } else if (esc == 110u8) { // 'n'
                    out.add(10u8)
                } else if (esc == 114u8) { // 'r'
                    out.add(13u8)
                } else if (esc == 116u8) { // 't'
                    out.add(9u8)
                } else if (esc == 117u8) { // 'u'
                    var cp = parseHex4()
                    if (cp < 0) {
                        return None
                    }
                    if (cp >= 0xD800 && cp <= 0xDBFF && pos + 2 <= len &&
                            data[pos] == 92u8 && data[pos + 1] == 117u8) {
                        pos += 2
                        let lo = parseHex4()
                        if (lo >= 0xDC00 && lo <= 0xDFFF) {
                            cp = 0x10000 + (((cp - 0xD800) << 10) | (lo - 0xDC00))
                        } else {
                            return None
                        }
                    }
                    pushUtf8(out, cp)
                } else {
                    return None
                }
            } else {
                out.add(b)
                pos += 1
            }
        }
        return None
    }

    func parseNumber(): ?JsonValue {
        let start = pos
        var neg = false
        if (data[pos] == 45u8) {
            neg = true
            pos += 1
        }
        if (pos >= len || data[pos] < 48u8 || data[pos] > 57u8) {
            return None
        }
        var acc: Int64 = 0
        var digits: Int64 = 0
        while (pos < len) {
            let b = data[pos]
            if (b >= 48u8 && b <= 57u8) {
                if (digits < 18) {
                    acc = acc * 10 + Int64(b - 48u8)
                }
                digits += 1
                pos += 1
            } else {
                break
            }
        }
        var isFloat = false
        if (pos < len && data[pos] == 46u8) { // '.'
            isFloat = true
            pos += 1
            while (pos < len && data[pos] >= 48u8 && data[pos] <= 57u8) {
                pos += 1
            }
        }
        if (pos < len && (data[pos] == 101u8 || data[pos] == 69u8)) { // 'e' / 'E'
            isFloat = true
            pos += 1
            if (pos < len && (data[pos] == 43u8 || data[pos] == 45u8)) {
                pos += 1
            }
            while (pos < len && data[pos] >= 48u8 && data[pos] <= 57u8) {
                pos += 1
            }
        }
        if (!isFloat && digits <= 18) {
            return Some(JInt(if (neg) { -acc } else { acc }))
        }
        let s = String.fromUtf8(data[start..pos])
        var fv: Float64 = 0.0
        var si: Int64 = 0
        let sb = s.toArray()
        var frac: Float64 = 0.0
        var scale: Float64 = 0.1
        var seenDot = false
        if (sb.size > 0 && sb[0] == 45u8) {
            si = 1
        }
        while (si < sb.size) {
            let c = sb[si]
            if (c == 46u8) {
                seenDot = true
            } else if (c >= 48u8 && c <= 57u8) {
                if (!seenDot) {
                    fv = fv * 10.0 + Float64(c - 48u8)
                } else {
                    frac += Float64(c - 48u8) * scale
                    scale *= 0.1
                }
            } else {
                break
            }
            si += 1
        }
        let total = fv + frac
        return Some(JFloat(if (neg) { -total } else { total }))
    }
}

func parseJson(s: String): ?JsonValue {
    let p = JsonParser(s)
    return p.parse()
}

func appendJsonStr(sb: StringBuilder, s: String): Unit {
    sb.append("\"")
    let bytes = s.toArray()
    var last: Int64 = 0
    var i: Int64 = 0
    let n = bytes.size
    while (i < n) {
        let b = bytes[i]
        if (b == 34u8 || b == 92u8 || b < 32u8) {
            if (i > last) {
                sb.append(String.fromUtf8(bytes[last..i]))
            }
            if (b == 34u8) {
                sb.append("\\\"")
            } else if (b == 92u8) {
                sb.append("\\\\")
            } else if (b == 10u8) {
                sb.append("\\n")
            } else if (b == 13u8) {
                sb.append("\\r")
            } else if (b == 9u8) {
                sb.append("\\t")
            } else if (b == 8u8) {
                sb.append("\\b")
            } else if (b == 12u8) {
                sb.append("\\f")
            } else {
                let hex = "0123456789abcdef"
                let hi = Int64(b >> 4)
                let lo = Int64(b & 15u8)
                sb.append("\\u00")
                sb.append(Rune(hex[hi]))
                sb.append(Rune(hex[lo]))
            }
            last = i + 1
        }
        i += 1
    }
    if (last == 0) {
        sb.append(s)
    } else if (last < n) {
        sb.append(String.fromUtf8(bytes[last..n]))
    }
    sb.append("\"")
}

func stringifyInto(sb: StringBuilder, v: JsonValue): Unit {
    match (v) {
        case JNull => sb.append("null")
        case JBool(b) => sb.append(if (b) { "true" } else { "false" })
        case JInt(n) => sb.append(n)
        case JFloat(f) => sb.append(f)
        case JStr(s) => appendJsonStr(sb, s)
        case JArr(arr) =>
            sb.append("[")
            var i: Int64 = 0
            while (i < arr.size) {
                if (i > 0) {
                    sb.append(",")
                }
                stringifyInto(sb, arr[i])
                i += 1
            }
            sb.append("]")
        case JObj(obj) =>
            sb.append("{")
            var first = true
            for ((k, valItem) in obj) {
                if (!first) {
                    sb.append(",")
                }
                first = false
                appendJsonStr(sb, k)
                sb.append(":")
                stringifyInto(sb, valItem)
            }
            sb.append("}")
    }
}

func stringifyJson(v: JsonValue): String {
    let sb = StringBuilder(4096)
    stringifyInto(sb, v)
    return sb.toString()
}

func getObjStr(v: JsonValue, key: String): String {
    match (v) {
        case JObj(m) =>
            match (m.get(key)) {
                case Some(JStr(s)) => return s
                case _ => return ""
            }
        case _ => return ""
    }
}

func getObjInt(v: JsonValue, key: String): Int64 {
    match (v) {
        case JObj(m) =>
            match (m.get(key)) {
                case Some(JInt(n)) => return n
                case _ => return 0
            }
        case _ => return 0
    }
}

func buildGiantJson(records: Int64): String {
    let sb = StringBuilder(records * 128)
    sb.append("[")
    var i: Int64 = 0
    while (i < records) {
        if (i > 0) {
            sb.append(",")
        }
        sb.append("{\"id\":")
        sb.append(i)
        sb.append(",\"name\":\"user_")
        sb.append(i)
        sb.append("\",\"active\":")
        sb.append(if ((i & 1) == 0) { "true" } else { "false" })
        sb.append(",\"score\":")
        sb.append(i * 3 + 7)
        sb.append(",\"tags\":[\"t0\",\"t1\",\"t2\"],\"meta\":{\"region\":\"us-east\",\"tier\":")
        sb.append(i & 3)
        sb.append("}}")
        i += 1
    }
    sb.append("]")
    return sb.toString()
}

func buildEscapedJson(records: Int64): String {
    let sb = StringBuilder(records * 128)
    sb.append("[")
    var i: Int64 = 0
    while (i < records) {
        if (i > 0) {
            sb.append(",")
        }
        sb.append("{\"k\":")
        sb.append(i)
        sb.append(",\"msg\":\"line1\\n\\t\\\"quoted\\\"\\\\slash\\/path\\u4e16\\u754c\\u001f_")
        sb.append(i)
        sb.append("\"}")
        i += 1
    }
    sb.append("]")
    return sb.toString()
}

func buildShortKeyBatch(records: Int64): String {
    let sb = StringBuilder(records * 64)
    sb.append("[")
    var i: Int64 = 0
    while (i < records) {
        if (i > 0) {
            sb.append(",")
        }
        sb.append("{\"id\":")
        sb.append(i)
        sb.append(",\"x\":")
        sb.append(i * 2)
        sb.append(",\"y\":")
        sb.append(i * 3)
        sb.append(",\"ok\":true,\"t\":\"ab\"}")
        i += 1
    }
    sb.append("]")
    return sb.toString()
}

func benchParseAndStringifyGiant(giantJson: String, rounds: Int64): (Int64, Int64, Int64, Int64) {
    var parsedCount: Int64 = 0
    var lastDoc: JsonValue = JNull
    let tParse0 = MonoTime.now()
    var r: Int64 = 0
    while (r < rounds) {
        match (parseJson(giantJson)) {
            case Some(v) =>
                match (v) {
                    case JArr(arr) => parsedCount += arr.size
                    case _ => return (-1, 0, 0, 0)
                }
                lastDoc = v
            case None => return (-1, 0, 0, 0)
        }
        r += 1
    }
    let parseMs = (MonoTime.now() - tParse0).toMilliseconds()

    var outLenSum: Int64 = 0
    let tStr0 = MonoTime.now()
    r = 0
    while (r < rounds) {
        let s = stringifyJson(lastDoc)
        outLenSum += s.size
        r += 1
    }
    let stringifyMs = (MonoTime.now() - tStr0).toMilliseconds()
    return (parsedCount, outLenSum, parseMs, stringifyMs)
}

func benchParseEscaped(escJson: String, rounds: Int64): (Int64, Int64) {
    let t0 = MonoTime.now()
    var msgLenSum: Int64 = 0
    var r: Int64 = 0
    while (r < rounds) {
        match (parseJson(escJson)) {
            case Some(JArr(arr)) =>
                var i: Int64 = 0
                while (i < arr.size) {
                    msgLenSum += getObjStr(arr[i], "msg").size
                    i += 1
                }
            case _ => return (-1, 0)
        }
        r += 1
    }
    let ms = (MonoTime.now() - t0).toMilliseconds()
    return (msgLenSum, ms)
}

func benchShortKeyObjects(batchJson: String, singleRounds: Int64): (Int64, Int64) {
    let smallSamples: Array<String> = [
        "{\"id\":1,\"x\":2,\"y\":3,\"ok\":true,\"t\":\"a\"}",
        "{\"id\":2,\"x\":4,\"y\":6,\"ok\":false,\"t\":\"bc\"}",
        "{\"id\":3,\"x\":6,\"y\":9,\"ok\":true,\"t\":\"def\"}",
        "{\"id\":4,\"x\":8,\"y\":12,\"ok\":false,\"t\":\"gh\"}"
    ]
    let t0 = MonoTime.now()
    var sum: Int64 = 0
    match (parseJson(batchJson)) {
        case Some(JArr(arr)) =>
            var i: Int64 = 0
            while (i < arr.size) {
                let obj = arr[i]
                sum += getObjInt(obj, "x") + getObjInt(obj, "y")
                i += 1
            }
        case _ => return (-1, 0)
    }
    var r: Int64 = 0
    while (r < singleRounds) {
        match (parseJson(smallSamples[r & 3])) {
            case Some(obj) =>
                sum += getObjInt(obj, "id") + getObjInt(obj, "x")
            case None => return (-1, 0)
        }
        r += 1
    }
    let ms = (MonoTime.now() - t0).toMilliseconds()
    return (sum, ms)
}

main(): Int64 {
    let giantJson = buildGiantJson(2000)
    let escJson = buildEscapedJson(2000)
    let shortBatchJson = buildShortKeyBatch(10000)

    let t0 = MonoTime.now()
    let (giantCount, giantOutLen, parseGiantMs, stringifyGiantMs) = benchParseAndStringifyGiant(giantJson, 5)
    let (escLenSum, parseEscMs) = benchParseEscaped(escJson, 5)
    let (shortSum, shortKeysMs) = benchShortKeyObjects(shortBatchJson, 20000)
    let elapsedMs = (MonoTime.now() - t0).toMilliseconds()

    let checksum = giantCount ^ giantOutLen ^ (escLenSum * 13) ^ (shortSum * 7)
    println("json parse_giant_ms=${parseGiantMs} stringify_giant_ms=${stringifyGiantMs} parse_esc_ms=${parseEscMs} short_keys_ms=${shortKeysMs} checksum=${checksum}")
    println("elapsed_ms=${elapsedMs}")

    if (giantCount == 10000 && checksum == 1745113832) {
        return 0
    }
    return 1
}
