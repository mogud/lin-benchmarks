// JSON Parser & Serializer Benchmark (Rust serde_json)
// Exercises large JSON parse/stringify, escape-heavy string parsing,
// and <16B short-key small-object parsing.
use serde_json::Value;
use std::fmt::Write;
use std::time::Instant;

fn build_giant_json(records: i64) -> String {
    let mut sb = String::with_capacity((records * 128) as usize);
    sb.push('[');
    for i in 0..records {
        if i > 0 {
            sb.push(',');
        }
        let _ = write!(
            &mut sb,
            r#"{{"id":{},"name":"user_{}","active":{},"score":{},"tags":["t0","t1","t2"],"meta":{{"region":"us-east","tier":{}}}}}"#,
            i,
            i,
            (i & 1) == 0,
            i * 3 + 7,
            i & 3
        );
    }
    sb.push(']');
    sb
}

fn build_escaped_json(records: i64) -> String {
    let mut sb = String::with_capacity((records * 128) as usize);
    sb.push('[');
    for i in 0..records {
        if i > 0 {
            sb.push(',');
        }
        let _ = write!(
            &mut sb,
            r#"{{"k":{},"msg":"line1\n\t\"quoted\"\\slash\/path\u4e16\u754c\u001f_{}"}}"#,
            i, i
        );
    }
    sb.push(']');
    sb
}

fn build_short_key_batch(records: i64) -> String {
    let mut sb = String::with_capacity((records * 64) as usize);
    sb.push('[');
    for i in 0..records {
        if i > 0 {
            sb.push(',');
        }
        let _ = write!(
            &mut sb,
            r#"{{"id":{},"x":{},"y":{},"ok":true,"t":"ab"}}"#,
            i,
            i * 2,
            i * 3
        );
    }
    sb.push(']');
    sb
}

fn bench_parse_and_stringify_giant(giant_json: &str, rounds: usize) -> (i64, i64, u128, u128) {
    let mut parsed_count: i64 = 0;
    let mut last_doc = Value::Null;
    let t_parse0 = Instant::now();
    for _ in 0..rounds {
        let v: Value = match serde_json::from_str(giant_json) {
            Ok(v) => v,
            Err(_) => return (-1, 0, 0, 0),
        };
        if let Some(arr) = v.as_array() {
            parsed_count += arr.len() as i64;
        }
        last_doc = v;
    }
    let parse_ms = t_parse0.elapsed().as_millis();

    let mut out_len_sum: i64 = 0;
    let t_str0 = Instant::now();
    for _ in 0..rounds {
        let s = serde_json::to_string(&last_doc).unwrap();
        out_len_sum += s.len() as i64;
    }
    let stringify_ms = t_str0.elapsed().as_millis();
    (parsed_count, out_len_sum, parse_ms, stringify_ms)
}

fn bench_parse_escaped(esc_json: &str, rounds: usize) -> (i64, u128) {
    let t0 = Instant::now();
    let mut msg_len_sum: i64 = 0;
    for _ in 0..rounds {
        let v: Value = match serde_json::from_str(esc_json) {
            Ok(v) => v,
            Err(_) => return (-1, 0),
        };
        if let Some(arr) = v.as_array() {
            for item in arr {
                if let Some(s) = item.get("msg").and_then(|x| x.as_str()) {
                    msg_len_sum += s.len() as i64;
                }
            }
        }
    }
    (msg_len_sum, t0.elapsed().as_millis())
}

fn bench_short_key_objects(batch_json: &str, single_rounds: usize) -> (i64, u128) {
    let small_samples = [
        r#"{"id":1,"x":2,"y":3,"ok":true,"t":"a"}"#,
        r#"{"id":2,"x":4,"y":6,"ok":false,"t":"bc"}"#,
        r#"{"id":3,"x":6,"y":9,"ok":true,"t":"def"}"#,
        r#"{"id":4,"x":8,"y":12,"ok":false,"t":"gh"}"#,
    ];
    let t0 = Instant::now();
    let mut sum: i64 = 0;
    let arr_val: Value = match serde_json::from_str(batch_json) {
        Ok(v) => v,
        Err(_) => return (-1, 0),
    };
    if let Some(arr) = arr_val.as_array() {
        for obj in arr {
            let x = obj.get("x").and_then(|v| v.as_i64()).unwrap_or(0);
            let y = obj.get("y").and_then(|v| v.as_i64()).unwrap_or(0);
            sum += x + y;
        }
    }
    for r in 0..single_rounds {
        let obj: Value = match serde_json::from_str(small_samples[r & 3]) {
            Ok(v) => v,
            Err(_) => return (-1, 0),
        };
        let id = obj.get("id").and_then(|v| v.as_i64()).unwrap_or(0);
        let x = obj.get("x").and_then(|v| v.as_i64()).unwrap_or(0);
        sum += id + x;
    }
    (sum, t0.elapsed().as_millis())
}

fn main() {
    let giant_json = build_giant_json(2000);
    let esc_json = build_escaped_json(2000);
    let short_batch_json = build_short_key_batch(10000);

    let t0 = Instant::now();
    let (giant_count, giant_out_len, parse_giant_ms, stringify_giant_ms) =
        bench_parse_and_stringify_giant(&giant_json, 5);
    let (esc_len_sum, parse_esc_ms) = bench_parse_escaped(&esc_json, 5);
    let (short_sum, short_keys_ms) = bench_short_key_objects(&short_batch_json, 20000);
    let elapsed_ms = t0.elapsed().as_millis();

    let checksum = giant_count ^ giant_out_len ^ (esc_len_sum * 13) ^ (short_sum * 7);
    println!(
        "json parse_giant_ms={} stringify_giant_ms={} parse_esc_ms={} short_keys_ms={} checksum={}",
        parse_giant_ms, stringify_giant_ms, parse_esc_ms, short_keys_ms, checksum
    );
    println!("elapsed_ms={}", elapsed_ms);

    if giant_count != 10000 || checksum != 1745113832 {
        std::process::exit(1);
    }
}
