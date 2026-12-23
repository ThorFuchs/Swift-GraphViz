// SPDX-License-Identifier: Apache-2.0
//! DOT to SVG or geometry: validate, lay out offline, and check the output before it leaves.

use std::collections::HashSet;
use std::sync::{Mutex, Once};

use graphviz_pure::{GlobalAttrs, LayoutOptions};
use graphviz_pure_core::charset::Decoded;
use graphviz_pure_core::graph::AttrMap;
use graphviz_pure_core::GraphvizErrorKind;

use crate::geometry::{self, Problem};
use crate::validate::{self, Limits};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u32)]
pub enum Status {
    Ok = 0,
    InvalidInput = 1,
    LimitExceeded = 2,
    RenderFailed = 3,
    Internal = 4,
}

/// The layout engines, numbered as in the C header. The graph's `layout`
/// attribute takes precedence, as in Graphviz.
pub const ENGINES: &[&str] = &["dot", "dot", "neato", "fdp", "sfdp", "twopi", "circo", "osage", "patchwork"];

pub struct Options {
    pub engine: u32,
    pub maximum_length: usize,
    pub limits: Limits,
    pub maximum_dimension: f64,
}

#[derive(Debug)]
pub struct Output {
    pub svg: String,
    pub layout_json: String,
    pub width: f64,
    pub height: f64,
    pub warnings: String,
}

#[derive(Debug)]
pub struct Failure {
    pub status: Status,
    pub message: String,
    pub line: u32,
    pub column: u32,
}

impl Failure {
    fn new(status: Status, message: impl Into<String>) -> Self {
        Self { status, message: message.into(), line: 0, column: 0 }
    }
}

/// graphviz-pure keeps some state per process; one render at a time keeps its
/// warnings and caches tied to the graph that caused them.
static LOCK: Mutex<()> = Mutex::new(());
static OFFLINE: Once = Once::new();

pub fn render(source: &str, options: &Options) -> Result<Output, Failure> {
    produce(source, options, false)
}

pub fn layout(source: &str, options: &Options) -> Result<Output, Failure> {
    produce(source, options, true)
}

fn produce(source: &str, options: &Options, geometry: bool) -> Result<Output, Failure> {
    if source.len() > options.maximum_length {
        return Err(Failure::new(Status::LimitExceeded, format!("The graph exceeds {} bytes", options.maximum_length)));
    }
    let engine = *ENGINES
        .get(options.engine as usize)
        .ok_or_else(|| Failure::new(Status::InvalidInput, format!("Unknown layout engine {}", options.engine)))?;
    // Graphviz's switch for servers: image and shape files are never opened.
    OFFLINE.call_once(|| graphviz_pure_core::usershape::set_server_name(Some("Swift-GraphViz")));
    let _guard = LOCK.lock().unwrap_or_else(|poisoned| poisoned.into_inner());

    let globals = GlobalAttrs {
        graph: AttrMap::from_plain([("bgcolor".to_string(), "transparent".to_string())]),
        node: AttrMap::new(),
        edge: AttrMap::new(),
    };
    let decoded = Decoded::from_text(source);
    let graphs = graphviz_pure_parser::parse_dot_all(decoded.as_str(), &globals).map_err(|error| Failure {
        status: Status::InvalidInput,
        message: error.message().to_string(),
        line: error.line().unwrap_or(0),
        column: error.column().unwrap_or(0),
    })?;
    match graphs.len() {
        1 => {}
        0 => return Err(Failure::new(Status::InvalidInput, "The source contains no graph")),
        _ => return Err(Failure::new(Status::InvalidInput, "The source contains more than one graph")),
    }
    if let Err(rejection) = validate::check(&graphs[0], &options.limits) {
        let (line, column) = rejection.needle.as_deref().and_then(|n| validate::locate(source, n)).unwrap_or((0, 0));
        let status = if rejection.needle.is_none() { Status::LimitExceeded } else { Status::InvalidInput };
        return Err(Failure { status, message: rejection.message, line, column });
    }

    let format = if geometry { "json0" } else { "svg" };
    let rendered = graphviz_pure::render_dot_all_with_options(source, engine, format, &globals, LayoutOptions::default())
        .map_err(|error| {
            let status = match error.kind() {
                GraphvizErrorKind::Syntax | GraphvizErrorKind::Attribute => Status::InvalidInput,
                _ => Status::RenderFailed,
            };
            Failure { status, message: error.message().to_string(), line: error.line().unwrap_or(0), column: error.column().unwrap_or(0) }
        })?;
    let mut warnings: Vec<String> = rendered.diagnostics().iter().map(|d| d.message().trim_end().to_string()).collect();
    if geometry {
        let layout_json = rendered.into_output().into_iter().next()
            .ok_or_else(|| Failure::new(Status::RenderFailed, "No layout was produced"))?;
        let engine = validate::effective_engine(&graphs[0], engine);
        let checked = geometry::check(&graphs[0], engine, &layout_json, options.maximum_dimension).map_err(|problem| match problem {
            Problem::TooLarge(message) => Failure::new(Status::LimitExceeded, message),
            Problem::Invalid(message) => Failure::new(Status::RenderFailed, message),
        })?;
        warnings.extend(checked.missing.iter().map(|edge| format!("Warning: the edge {edge} has no route in the layout")));
        let (width, height) = checked.size;
        return Ok(Output { svg: String::new(), layout_json: checked.json, width, height, warnings: warnings.join("\n") });
    }
    let svg = rendered.into_output().into_iter().next().ok_or_else(|| Failure::new(Status::RenderFailed, "No SVG was produced"))?;
    let svg = strip_prolog(&svg).ok_or_else(|| Failure::new(Status::Internal, "The SVG has no root element"))?;
    let checked = inspect_output(&svg).map_err(|message| Failure::new(Status::Internal, message))?;
    let (width, height) = checked.size;
    if width > options.maximum_dimension || height > options.maximum_dimension {
        return Err(Failure::new(Status::LimitExceeded, format!("The drawing is larger than {} points", options.maximum_dimension)));
    }
    // Never hand out an incomplete drawing silently: name every edge Graphviz left out.
    for edge in validate::missing_edges(&graphs[0], engine, &checked.edge_ids) {
        warnings.push(format!("Warning: the edge {edge} could not be drawn and is missing from the SVG"));
    }
    Ok(Output { svg, layout_json: String::new(), width, height, warnings: warnings.join("\n") })
}

/// The SVG from its root element on: without the XML declaration, the doctype
/// (which names an external DTD) and the generator comments.
fn strip_prolog(svg: &str) -> Option<String> {
    let start = svg.find("<svg")?;
    Some(svg[start..].trim_end().to_string() + "\n")
}

/// The drawing elements Graphviz writes. `a` carries tooltips; links are rejected
/// before layout, and any `href` fails the attribute check below.
const ELEMENTS: &[&str] = &[
    "svg", "g", "a", "title", "polygon", "polyline", "ellipse", "path", "text", "tspan", "defs", "linearGradient",
    "radialGradient", "stop",
];

/// Checks that the SVG holds only drawing elements and refers to nothing outside
/// itself, and returns its size in points.
#[cfg(test)]
pub fn check_output(svg: &str) -> Result<(f64, f64), String> {
    inspect_output(svg).map(|checked| checked.size)
}

/// What the output check learns about an SVG.
pub struct CheckedOutput {
    /// The width and height in points.
    pub size: (f64, f64),
    /// The `id` of every group whose class includes `edge`: the edges drawn.
    pub edge_ids: HashSet<String>,
}

/// [`check_output`], also collecting the drawn edges.
pub fn inspect_output(svg: &str) -> Result<CheckedOutput, String> {
    let options = roxmltree::ParsingOptions { allow_dtd: false, nodes_limit: 10_000_000, ..Default::default() };
    let document = roxmltree::Document::parse_with_options(svg, options).map_err(|e| format!("The SVG is not well-formed: {e}"))?;
    let mut edge_ids = HashSet::new();
    for node in document.descendants() {
        if node.is_pi() {
            return Err("The SVG contains a processing instruction".into());
        }
        if !node.is_element() {
            continue;
        }
        let name = node.tag_name().name();
        if !ELEMENTS.contains(&name) {
            return Err(format!("The SVG contains a <{name}> element"));
        }
        if name == "g"
            && let Some(id) = node.attribute("id")
            && node.attribute("class").is_some_and(|class| class.split_ascii_whitespace().any(|c| c == "edge"))
        {
            edge_ids.insert(id.to_string());
        }
        for attribute in node.attributes() {
            let attribute_name = attribute.name().to_ascii_lowercase();
            let value = attribute.value().to_ascii_lowercase();
            if attribute_name.starts_with("on") || attribute_name == "href" || attribute_name == "src" {
                return Err(format!("The SVG contains a \"{}\" attribute", attribute.name()));
            }
            if value.contains("url(") && !value.replace(' ', "").split("url(").skip(1).all(|rest| rest.starts_with('#')) {
                return Err("The SVG refers to an external resource".into());
            }
        }
    }
    let root = document.root_element();
    let size = |name: &str| -> Result<f64, String> {
        let value = root.attribute(name).ok_or_else(|| format!("The SVG has no {name}"))?;
        let number = value.trim_end_matches("pt").parse::<f64>().map_err(|_| format!("Invalid SVG {name} \"{value}\""))?;
        if number.is_finite() && number > 0.0 { Ok(number) } else { Err(format!("Invalid SVG {name} \"{value}\"")) }
    };
    Ok(CheckedOutput { size: (size("width")?, size("height")?), edge_ids })
}
