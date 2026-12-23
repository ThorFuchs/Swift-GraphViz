// SPDX-License-Identifier: Apache-2.0
//! Checks json0 against the parsed graph and wraps it for the Swift decoder.
//!
//! json0 numbers its objects anew and drops the source order of fdp's edges to clusters. Edges
//! with the same ends keep their order in every engine, so the n-th edge from a to b in the
//! document is the n-th edge from a to b in the graph.

use std::collections::{BTreeMap, HashMap, HashSet, VecDeque};
use std::fmt::Write;

use graphviz_pure_core::Graph;
use graphviz_pure_core::graph::{EdgeData, GraphKind, NodeId, Port};

/// The largest result handed out, in bytes.
pub const MAXIMUM_BYTES: usize = 16 * 1024 * 1024;
/// The largest magnitude of any coordinate. The bounding box has the tighter limit of the options.
const MAXIMUM_COORDINATE: f64 = 1_000_000.0;

#[derive(Debug)]
pub struct Checked {
    /// `{"format":1,"engine":…,"routes":…,"clusters":…,"expected":[…],"layout":<json0>}`
    pub json: String,
    pub size: (f64, f64),
    /// Visible edges without a route, as `tail -> head`.
    pub missing: Vec<String>,
}

#[derive(Debug)]
pub enum Problem {
    TooLarge(String),
    Invalid(String),
}

/// An independent list of what the layout must contain, taken from the parsed graph.
struct ExpectedEdge<'a> {
    tail: &'a str,
    head: &'a str,
    tail_port: String,
    head_port: String,
    invisible: bool,
    /// A `pos` of the input, which json0 repeats for an edge the layout dropped.
    input_position: Option<&'a String>,
}

impl<'a> ExpectedEdge<'a> {
    fn new(graph: &'a Graph, edge: &'a EdgeData) -> Self {
        let name = |id: NodeId| graph.nodes.get(id.0 as usize).map_or("", |node| node.name.as_str());
        Self {
            tail: name(edge.tail),
            head: name(edge.head),
            tail_port: port(&edge.tail_port, edge.attrs.get("tailport")),
            head_port: port(&edge.head_port, edge.attrs.get("headport")),
            invisible: is_invisible(edge.attrs.get("style")),
            input_position: edge.attrs.get("pos"),
        }
    }
}

/// Whether a `style` value contains `invis`.
pub fn is_invisible(style: Option<&String>) -> bool {
    style.is_some_and(|style| style.split(|c: char| c == ',' || c.is_whitespace()).any(|item| item.eq_ignore_ascii_case("invis")))
}

/// The port as json0 writes it: an attribute wins over the `node:port` syntax.
fn port(port: &Port, attribute: Option<&String>) -> String {
    if let Some(value) = attribute {
        return value.clone();
    }
    [&port.name, &port.compass].into_iter().flatten().map(String::as_str).collect::<Vec<_>>().join(":")
}

pub fn check(graph: &Graph, engine: &str, json0: &str, maximum_dimension: f64) -> Result<Checked, Problem> {
    if json0.len() > MAXIMUM_BYTES {
        return Err(too_large());
    }
    let document = Json::parse(json0).ok_or_else(|| Problem::Invalid("The layout isn't valid JSON".into()))?;
    let bounds = numbers(document.text("bb").unwrap_or(""), ',').filter(|b| b.len() == 4).ok_or_else(|| invalid("bounds"))?;
    let size = (bounds[2] - bounds[0], bounds[3] - bounds[1]);
    if size.0 < 0.0 || size.1 < 0.0 {
        return Err(invalid("bounds"));
    }
    if size.0 > maximum_dimension || size.1 > maximum_dimension {
        return Err(Problem::TooLarge(format!("The drawing is larger than {maximum_dimension} points")));
    }

    let clusters_drawn = matches!(engine, "dot" | "fdp" | "osage" | "patchwork");
    let splines = graph.graph_attrs.get("splines").map(|value| value.trim().to_ascii_lowercase());
    let routes = engine != "patchwork" && !splines.is_some_and(|value| value.is_empty() || value == "none");

    let mut names: HashMap<i64, &str> = HashMap::new();
    let mut nodes = HashSet::new();
    for object in document.list("objects") {
        let (Some(id), Some(name)) = (object.integer("_gvid"), object.text("name")) else {
            return Err(Problem::Invalid("The layout has an object without a name".into()));
        };
        if names.insert(id, name).is_some() {
            return Err(Problem::Invalid(format!("The layout repeats an object number: {name}")));
        }
        // Only subgraphs lack a position.
        if let Some(position) = object.text("pos") {
            let center = numbers(position.trim_end_matches('!'), ',').filter(|p| p.len() >= 2);
            let extent = |key| object.text(key).and_then(finite).filter(|value: &f64| *value >= 0.0 && *value * 72.0 <= maximum_dimension);
            if center.is_none() || extent("width").is_none() || extent("height").is_none() {
                return Err(invalid(&format!("geometry of the node {name}")));
            }
            if !nodes.insert(name) {
                return Err(Problem::Invalid(format!("Two nodes share the name {name}")));
            }
        } else if clusters_drawn && let Some(value) = object.text("bb").filter(|value| !value.is_empty())
            && numbers(value, ',').is_none_or(|b| b.len() != 4 || b[2] < b[0] || b[3] < b[1])
        {
            return Err(invalid(&format!("bounds of the subgraph {name}")));
        }
    }
    // fdp turns an edge's `cluster_x` end into the cluster of that name and drops the node.
    let clusters: HashSet<&str> = graph.subgraphs.iter().filter(|s| s.is_cluster).map(|s| s.name.as_str()).collect();
    for node in &graph.nodes {
        let is_cluster_end = engine == "fdp" && clusters.contains(node.name.as_str());
        if !is_cluster_end && !nodes.contains(node.name.as_str()) {
            return Err(Problem::Invalid(format!("The layout lost the node {}", node.name)));
        }
    }

    let edges = document.list("edges");
    let mut found: HashMap<(&str, &str), VecDeque<usize>> = HashMap::new();
    for (index, edge) in edges.iter().enumerate() {
        let end = |key| edge.integer(key).and_then(|id| names.get(&id).copied());
        let (Some(tail), Some(head)) = (end("tail"), end("head")) else {
            return Err(Problem::Invalid("The layout has an edge without an end".into()));
        };
        found.entry((tail, head)).or_default().push_back(index);
    }
    let arrow = if matches!(graph.kind, GraphKind::Directed) { "->" } else { "--" };
    let mut expected_json = String::new();
    let mut missing = Vec::new();
    for (index, source) in graph.edges.iter().enumerate() {
        let expected = ExpectedEdge::new(graph, source);
        let place = found.get_mut(&(expected.tail, expected.head)).and_then(VecDeque::pop_front);
        // fdp deletes an edge between a cluster and its own content.
        if place.is_none() && !(engine == "fdp" && (clusters.contains(expected.tail) || clusters.contains(expected.head))) {
            return Err(Problem::Invalid(format!("The layout lost the edge {} {arrow} {}", expected.tail, expected.head)));
        }
        let edge = place.map(|place| &edges[place]);
        let position = edge.and_then(|edge| edge.text("pos")).filter(|position| !position.is_empty() && expected.input_position.is_none_or(|input| input != position));
        if let Some(position) = position && !is_route(position) {
            return Err(invalid(&format!("route of the edge {} {arrow} {}", expected.tail, expected.head)));
        }
        let routed = routes && position.is_some();
        if routes && !routed && !expected.invisible {
            let with_port = |name: &str, port: &str| if port.is_empty() { name.to_string() } else { format!("{name}:{port}") };
            missing.push(format!("{} {arrow} {}", with_port(expected.tail, &expected.tail_port), with_port(expected.head, &expected.head_port)));
        }
        if index > 0 {
            expected_json.push(',');
        }
        expected_json.push_str("{\"tail\":");
        quote(expected.tail, &mut expected_json);
        expected_json.push_str(",\"head\":");
        quote(expected.head, &mut expected_json);
        for (key, value) in [("tailPort", &expected.tail_port), ("headPort", &expected.head_port)] {
            if !value.is_empty() {
                let _ = write!(expected_json, ",\"{key}\":");
                quote(value, &mut expected_json);
            }
        }
        let _ = write!(expected_json, ",\"invisible\":{},\"routed\":{routed}", expected.invisible);
        if let Some(place) = place {
            let _ = write!(expected_json, ",\"edge\":{place}");
        }
        expected_json.push('}');
    }
    if let Some(((tail, head), _)) = found.iter().find(|(_, rest)| !rest.is_empty()) {
        return Err(Problem::Invalid(format!("The layout added an edge {tail} {arrow} {head}")));
    }
    let json = format!(
        "{{\"format\":1,\"engine\":\"{engine}\",\"routes\":{routes},\"clusters\":{clusters_drawn},\"expected\":[{expected_json}],\"layout\":{}}}",
        json0.trim_end()
    );
    if json.len() > MAXIMUM_BYTES {
        return Err(too_large());
    }
    Ok(Checked { json, size, missing })
}

fn too_large() -> Problem {
    Problem::TooLarge(format!("The layout exceeds {MAXIMUM_BYTES} bytes"))
}

fn invalid(what: &str) -> Problem {
    Problem::Invalid(format!("The layout has invalid {what}"))
}

fn finite(text: &str) -> Option<f64> {
    text.trim().parse::<f64>().ok().filter(|value| value.is_finite() && value.abs() <= MAXIMUM_COORDINATE)
}

fn numbers(text: &str, separator: char) -> Option<Vec<f64>> {
    text.split(separator).map(finite).collect()
}

/// `[s,x,y] [e,x,y] p0 c c p c c p …`, with `;` between splines.
fn is_route(text: &str) -> bool {
    text.split(';').all(|spline| {
        let mut count = 0;
        for item in spline.split_ascii_whitespace() {
            let point = item.strip_prefix("s,").or_else(|| item.strip_prefix("e,"));
            if point.is_some() && count > 0 {
                return false;
            }
            if numbers(point.unwrap_or(item), ',').is_none_or(|p| p.len() < 2) {
                return false;
            }
            count += usize::from(point.is_none());
        }
        count >= 4 && count % 3 == 1
    })
}

fn quote(text: &str, out: &mut String) {
    out.push('"');
    for c in text.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            c if (c as u32) < 0x20 => { let _ = write!(out, "\\u{:04x}", c as u32); }
            c => out.push(c),
        }
    }
    out.push('"');
}

/// A JSON value. Just enough to read json0 strictly without another dependency.
enum Json {
    Object(BTreeMap<String, Json>),
    Array(Vec<Json>),
    String(String),
    Number(f64),
    Other,
}

impl Json {
    fn parse(text: &str) -> Option<Json> {
        let mut reader = Reader { text, at: 0 };
        let value = reader.value(0)?;
        reader.space();
        (reader.at == text.len()).then_some(value)
    }

    fn get(&self, key: &str) -> Option<&Json> {
        if let Json::Object(values) = self { values.get(key) } else { None }
    }

    fn text(&self, key: &str) -> Option<&str> {
        if let Some(Json::String(value)) = self.get(key) { Some(value) } else { None }
    }

    fn integer(&self, key: &str) -> Option<i64> {
        if let Some(Json::Number(value)) = self.get(key) { Some(*value as i64).filter(|i| *i >= 0 && *i as f64 == *value) } else { None }
    }

    fn list(&self, key: &str) -> &[Json] {
        if let Some(Json::Array(values)) = self.get(key) { values } else { &[] }
    }
}

struct Reader<'a> {
    text: &'a str,
    at: usize,
}

impl Reader<'_> {
    fn peek(&self) -> Option<u8> {
        self.text.as_bytes().get(self.at).copied()
    }

    fn space(&mut self) {
        while self.peek().is_some_and(|c| matches!(c, b' ' | b'\n' | b'\r' | b'\t')) {
            self.at += 1;
        }
    }

    fn take(&mut self, byte: u8) -> Option<()> {
        self.space();
        (self.peek()? == byte).then(|| self.at += 1)
    }

    /// Items up to `end`, separated by commas.
    fn items(&mut self, end: u8, mut item: impl FnMut(&mut Self) -> Option<()>) -> Option<()> {
        self.at += 1;
        if self.take(end).is_some() {
            return Some(());
        }
        loop {
            item(self)?;
            if self.take(end).is_some() {
                return Some(());
            }
            self.take(b',')?;
        }
    }

    fn value(&mut self, depth: usize) -> Option<Json> {
        // json0 nests three levels deep.
        if depth > 16 {
            return None;
        }
        self.space();
        match self.peek()? {
            b'{' => {
                let mut values = BTreeMap::new();
                self.items(b'}', |reader| {
                    reader.space();
                    let key = reader.string()?;
                    reader.take(b':')?;
                    values.insert(key, reader.value(depth + 1)?).is_none().then_some(())
                })?;
                Some(Json::Object(values))
            }
            b'[' => {
                let mut values = Vec::new();
                self.items(b']', |reader| { values.push(reader.value(depth + 1)?); Some(()) })?;
                Some(Json::Array(values))
            }
            b'"' => self.string().map(Json::String),
            b'-' | b'0'..=b'9' => {
                let start = self.at;
                while self.peek().is_some_and(|c| matches!(c, b'0'..=b'9' | b'-' | b'+' | b'.' | b'e' | b'E')) {
                    self.at += 1;
                }
                self.text[start..self.at].parse().ok().map(Json::Number)
            }
            _ => ["true", "false", "null"].iter().find(|word| self.text[self.at..].starts_with(**word)).map(|word| {
                self.at += word.len();
                Json::Other
            }),
        }
    }

    fn string(&mut self) -> Option<String> {
        if self.peek()? != b'"' {
            return None;
        }
        self.at += 1;
        let mut result = String::new();
        let mut chars = self.text[self.at..].char_indices();
        while let Some((offset, c)) = chars.next() {
            match c {
                '"' => {
                    self.at += offset + 1;
                    return Some(result);
                }
                '\\' => match chars.next()?.1 {
                    'n' => result.push('\n'),
                    'r' => result.push('\r'),
                    't' => result.push('\t'),
                    'b' => result.push('\u{8}'),
                    'f' => result.push('\u{c}'),
                    c @ ('"' | '\\' | '/') => result.push(c),
                    // json0 writes no other escape.
                    _ => return None,
                },
                // graphviz-pure 1.2.0 copies other control characters, which JSON forbids.
                c if (c as u32) < 0x20 => return None,
                c => result.push(c),
            }
        }
        None
    }
}

#[cfg(test)]
mod tests {
    use super::{Json, is_route};

    #[test]
    fn json_is_read_strictly() {
        let value = Json::parse(" {\"a\": [1, {\"b\": \"x\\\"\\n\"}, true], \"n\": 7} ").unwrap();
        assert_eq!(value.list("a").len(), 3);
        assert_eq!(value.list("a")[1].text("b"), Some("x\"\n"));
        assert_eq!(value.integer("n"), Some(7));
        for bad in ["", "{", "{\"a\":1,}", "[1 2]", "{\"a\":1,\"a\":2}", "\"\u{1}\"", "{} x", "\"\\u0041\"", "nan"] {
            assert!(Json::parse(bad).is_none(), "{bad}");
        }
        assert!(Json::parse(&"[".repeat(100_000)).is_none());
    }

    #[test]
    fn routes_need_whole_finite_splines() {
        for good in ["0,0 1,1 2,2 3,3", "s,0,0 e,9,9 0,0 1,1 2,2 3,3 4,4 5,5 6,6", "0,0 1,1 2,2 3,3;4,4 5,5 6,6 7,7"] {
            assert!(is_route(good), "{good}");
        }
        for bad in ["", "0,0", "0,0 1,1 2,2", "0,0 1,1 2,2 nan,3", "0,0 1,1 2,2 3,inf", "0,0 1,1 2,2 3,3;", "0,0 e,1,1 1,1 2,2 3,3", "0,0 1,1 2,2 3,1e9"] {
            assert!(!is_route(bad), "{bad}");
        }
    }
}
