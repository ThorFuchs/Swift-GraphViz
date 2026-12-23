// SPDX-License-Identifier: Apache-2.0
//! Checks a parsed graph before layout: no links, images or files, safe font
//! names, bounded work. After layout, finds the edges the drawing left out.

use std::collections::HashSet;

use graphviz_pure_core::Graph;
use graphviz_pure_core::graph::AttrMap;

use crate::geometry::is_invisible;

/// Attributes that link, load a file or refer to a resource outside the graph.
/// Graphviz names are case-sensitive; these are matched without case.
pub const DENIED: &[&str] = &[
    "URL", "href", "target", "edgeURL", "edgehref", "edgetarget", "headURL", "headhref", "headtarget",
    "tailURL", "tailhref", "tailtarget", "labelURL", "labelhref", "labeltarget", "image", "imagepath",
    "shapefile", "stylesheet", "fontpath",
];

/// Attributes that set how much work a layout does, with the largest accepted value.
pub const BOUNDED: &[(&str, f64)] = &[
    ("maxiter", 100_000.0),
    ("nslimit", 1_000.0),
    ("nslimit1", 1_000.0),
    ("mclimit", 100.0),
    ("searchsize", 100_000.0),
    ("dpi", 1_000.0),
    ("resolution", 1_000.0),
];

/// HTML-like label elements and attributes that link or load a file.
const HTML_DENIED_TAGS: &[&str] = &["IMG"];
const HTML_DENIED_ATTRIBUTES: &[&str] = &["HREF", "URL", "TARGET", "SRC"];

/// Why a graph was rejected, and text to locate the problem in the source.
#[derive(Debug, PartialEq)]
pub struct Rejection {
    pub message: String,
    pub needle: Option<String>,
}

impl Rejection {
    fn new(message: String, needle: impl Into<String>) -> Self {
        Self { message, needle: Some(needle.into()) }
    }
}

pub struct Limits {
    pub maximum_nodes: usize,
    pub maximum_edges: usize,
}

/// Whether a font name has only letters, digits, spaces and `,.-_`, so it can't
/// leave the SVG attribute it is written to.
pub fn is_safe_font_name(value: &str) -> bool {
    !value.is_empty()
        && value.chars().count() <= 100
        && value.chars().all(|c| c.is_alphanumeric() || " ,.-_".contains(c))
}

pub fn check(graph: &Graph, limits: &Limits) -> Result<(), Rejection> {
    if graph.nodes.len() > limits.maximum_nodes {
        return Err(Rejection { message: format!("The graph has more than {} nodes", limits.maximum_nodes), needle: None });
    }
    if graph.edges.len() > limits.maximum_edges {
        return Err(Rejection { message: format!("The graph has more than {} edges", limits.maximum_edges), needle: None });
    }
    let mut maps: Vec<&AttrMap> = vec![&graph.graph_attrs, &graph.node_defaults, &graph.edge_defaults];
    for subgraph in &graph.subgraphs {
        maps.extend([&subgraph.graph_attrs, &subgraph.node_defaults, &subgraph.edge_defaults]);
    }
    maps.extend(graph.nodes.iter().map(|node| &node.attrs));
    maps.extend(graph.edges.iter().map(|edge| &edge.attrs));
    for map in maps {
        check_attributes(map)?;
    }
    Ok(())
}

fn check_attributes(map: &AttrMap) -> Result<(), Rejection> {
    for (key, value) in map.iter() {
        let key = key.as_str();
        let value = value.as_str();
        if DENIED.iter().any(|denied| denied.eq_ignore_ascii_case(key)) {
            return Err(Rejection::new(
                format!("Links, images and external files aren't allowed in a graph: \"{key}\""),
                key,
            ));
        }
        if key == "fontname" && !value.is_empty() && !is_safe_font_name(value) {
            return Err(Rejection::new(format!("Invalid font name \"{}\"", truncated(value)), key));
        }
        if let Some((_, maximum)) = BOUNDED.iter().find(|(name, _)| *name == key)
            && let Ok(number) = value.trim().parse::<f64>()
            && (number.is_nan() || number > *maximum)
        {
            return Err(Rejection::new(format!("\"{key}\" exceeds {maximum}"), key));
        }
        if map.is_html(key) {
            check_html(value)?;
        }
    }
    Ok(())
}

/// Scans the tags of an HTML-like label for elements and attributes that link or
/// load a file, and for unsafe font faces.
fn check_html(label: &str) -> Result<(), Rejection> {
    let mut rest = label;
    while let Some(start) = rest.find('<') {
        rest = &rest[start + 1..];
        let end = tag_end(rest);
        let tag = &rest[..end];
        rest = &rest[end..];
        let tag = tag.trim_start_matches('/');
        let name: String = tag.chars().take_while(|c| c.is_ascii_alphanumeric()).collect();
        if HTML_DENIED_TAGS.iter().any(|denied| denied.eq_ignore_ascii_case(&name)) {
            return Err(Rejection::new(format!("Images aren't allowed in a label: <{name}>"), name));
        }
        for (attribute, value) in html_attributes(&tag[name.len()..]) {
            if HTML_DENIED_ATTRIBUTES.iter().any(|denied| denied.eq_ignore_ascii_case(&attribute)) {
                return Err(Rejection::new(
                    format!("Links and images aren't allowed in a label: {attribute}"),
                    attribute,
                ));
            }
            if attribute.eq_ignore_ascii_case("FACE") && !is_safe_font_name(&value) {
                return Err(Rejection::new(format!("Invalid font name \"{}\"", truncated(&value)), attribute));
            }
        }
    }
    Ok(())
}

/// The index of the `>` that ends a tag, skipping quoted attribute values.
fn tag_end(text: &str) -> usize {
    let mut quote: Option<char> = None;
    for (index, c) in text.char_indices() {
        match (quote, c) {
            (Some(q), c) if c == q => quote = None,
            (Some(_), _) => {}
            (None, '"' | '\'') => quote = Some(c),
            (None, '>') => return index,
            _ => {}
        }
    }
    text.len()
}

/// `name="value"` pairs of a tag; a name without a value has an empty value.
fn html_attributes(text: &str) -> Vec<(String, String)> {
    let mut result = Vec::new();
    let chars: Vec<char> = text.chars().collect();
    let mut i = 0;
    while i < chars.len() {
        while i < chars.len() && !chars[i].is_alphanumeric() { i += 1; }
        let start = i;
        while i < chars.len() && (chars[i].is_alphanumeric() || chars[i] == '-' || chars[i] == '_') { i += 1; }
        if start == i { break; }
        let name: String = chars[start..i].iter().collect();
        while i < chars.len() && chars[i].is_whitespace() { i += 1; }
        let mut value = String::new();
        if i < chars.len() && chars[i] == '=' {
            i += 1;
            while i < chars.len() && chars[i].is_whitespace() { i += 1; }
            if i < chars.len() && (chars[i] == '"' || chars[i] == '\'') {
                let q = chars[i];
                i += 1;
                while i < chars.len() && chars[i] != q { value.push(chars[i]); i += 1; }
                i += 1;
            } else {
                while i < chars.len() && !chars[i].is_whitespace() { value.push(chars[i]); i += 1; }
            }
        }
        result.push((name, value));
    }
    result
}

fn truncated(value: &str) -> String {
    value.chars().take(60).collect()
}

/// The 1-based line and column (in UTF-8 bytes, as Graphviz counts) of the first occurrence of
/// `needle` as a whole word in `source`, preferring one followed by `=`.
pub fn locate(source: &str, needle: &str) -> Option<(u32, u32)> {
    let is_word = |c: char| c.is_alphanumeric() || c == '_';
    let mut fallback = None;
    for (offset, _) in source.match_indices(needle) {
        let before = source[..offset].chars().next_back();
        let after_text = &source[offset + needle.len()..];
        if before.is_some_and(is_word) || after_text.chars().next().is_some_and(is_word) {
            continue;
        }
        let quoted_before = before == Some('"');
        let rest = after_text.trim_start_matches('"').trim_start();
        let position = position(source, offset - usize::from(quoted_before));
        if rest.starts_with('=') {
            return Some(position);
        }
        fallback.get_or_insert(position);
    }
    fallback
}

fn position(source: &str, offset: usize) -> (u32, u32) {
    let before = &source[..offset];
    let line = before.matches('\n').count() + 1;
    let column = before.rsplit('\n').next().unwrap_or("").len() + 1;
    (line as u32, column as u32)
}

/// The engine that lays `graph` out: its `layout` attribute, or else the one asked for.
pub fn effective_engine<'a>(graph: &'a Graph, engine: &'a str) -> &'a str {
    graph.graph_attrs.get("layout").map(|value| value.trim()).filter(|value| !value.is_empty()).unwrap_or(engine)
}

/// The edges of `graph` that the SVG doesn't draw, as `tail -> head` (with ports), in
/// source order. Graphviz leaves an edge out of the SVG when it can't route it
/// (for example a flat edge to a record port between adjacent nodes), and only says
/// so in a warning that doesn't name a missing drawing.
///
/// `drawn` holds the `id` of every SVG group whose class includes `edge`. Graphviz
/// names an edge's group `edge<n>`, `n` being the edge's place in the source, unless
/// the edge sets `id`. Edges that are meant to be absent aren't reported: invisible
/// ones, and every edge of a layout or graph that doesn't draw all of them
/// (patchwork, layers, a viewport). An edge to a node named like a cluster isn't
/// checked: fdp draws it to the cluster as a new edge with a new number.
pub fn missing_edges(graph: &Graph, engine: &str, drawn: &HashSet<String>) -> Vec<String> {
    let attribute = |map: &AttrMap, key: &str| map.get(key).is_some_and(|value| !value.trim().is_empty());
    let layout = effective_engine(graph, engine);
    if layout == "patchwork" || ["layers", "layerselect", "viewport"].iter().any(|key| attribute(&graph.graph_attrs, key)) {
        return Vec::new();
    }
    let name = |node: graphviz_pure_core::graph::NodeId, port: &graphviz_pure_core::graph::Port| {
        let mut text = graph.nodes.get(node.0 as usize).map_or_else(String::new, |node| node.name.clone());
        for part in [&port.name, &port.compass].into_iter().flatten() {
            text.push(':');
            text.push_str(part);
        }
        text
    };
    let clusters: HashSet<&str> = graph.subgraphs.iter().filter(|subgraph| subgraph.is_cluster).map(|subgraph| subgraph.name.as_str()).collect();
    let is_cluster = |node: graphviz_pure_core::graph::NodeId| graph.nodes.get(node.0 as usize).is_some_and(|node| clusters.contains(node.name.as_str()));
    let arrow = if matches!(graph.kind, graphviz_pure_core::graph::GraphKind::Directed) { "->" } else { "--" };
    let mut missing = Vec::new();
    for (index, edge) in graph.edges.iter().enumerate() {
        if is_cluster(edge.tail) || is_cluster(edge.head) {
            continue;
        }
        let invisible = is_invisible(edge.attrs.get("style"));
        // An `id` may hold escapes such as `\E`, which Graphviz expands; such an edge can't be looked up.
        let id = match edge.attrs.get("id").filter(|id| !id.is_empty()) {
            Some(id) if id.contains('\\') => continue,
            Some(id) => id.clone(),
            None => format!("edge{}", edge.layout.seq.unwrap_or(index + 1)),
        };
        if !invisible && !drawn.contains(&id) {
            missing.push(format!("{} {arrow} {}", name(edge.tail, &edge.tail_port), name(edge.head, &edge.head_port)));
        }
    }
    missing
}
