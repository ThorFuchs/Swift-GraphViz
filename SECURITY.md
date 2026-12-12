# Security policy

Security fixes target the latest release. Older releases do not receive
backports.

Please report suspected vulnerabilities privately through [GitHub's private
vulnerability reporting](https://github.com/ThorFuchs/Swift-GraphViz/security/advisories/new).
Do not include exploit details in a public issue. Include the package and OS
versions, the affected API, and a minimal SVG that reproduces the problem.

Swift-GraphViz treats SVG as untrusted input: DTDs are rejected, the number of
XML nodes, the SVG length and the PNG size are limited, and `<image>` draws only
embedded raster data, never files or URLs. Rendering runs in-process without a
time limit; apps that render large untrusted SVG should bound it themselves.
If a problem lies in graphviz-pure, it may also need an upstream report.
