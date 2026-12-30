# GR.cr

[![Join the chat at https://gitter.im/crystal-data/bottle](https://badges.gitter.im/crystal-data/bottle.svg)](https://gitter.im/crystal-data/bottle?utm_source=badge&utm_medium=badge&utm_campaign=pr-badge&utm_content=badge)
[![.github/workflows/ci.yml](https://github.com/crystal-data/GR.cr/actions/workflows/ci.yml/badge.svg)](https://github.com/crystal-data/GR.cr/actions/workflows/ci.yml)
[![Lines of Code](https://img.shields.io/endpoint?url=https%3A%2F%2Ftokei.kojix2.net%2Fbadge%2Fgithub%2Fcrystal-data%2FGR.cr%2Flines)](https://tokei.kojix2.net/github/crystal-data/GR.cr)

<a href="https://github.com/red-data-tools/GR.rb"><img alt="GR.rb" src="https://user-images.githubusercontent.com/5798442/124949370-76312280-e04c-11eb-8e1e-e3a092284584.png" width="366" height="300" align="right"></a>

[Crystal](https://github.com/crystal-lang/crystal) bindings to [GR framework](https://github.com/sciapp/gr).

GR.cr has been forked from [gr-crystal](https://github.com/jmakino/gr-crystal) by [Jun Makino](https://github.com/jmakino).

## Installation

### GR Installation

#### [Official release](https://github.com/sciapp/gr/releases) - Linux, Mac, Windows

On Windows, extract `gr-*-Windows-x86_64-msvc.tar.gz` (MSVC) or
`gr-*-Windows-x86_64.tar.gz` (MinGW-w64). Keep `gr\fonts` alongside `gr\bin`.

```powershell
$gr = (Resolve-Path .\gr).Path
$env:CRYSTAL_LIBRARY_PATH = "$gr\lib;$(crystal env CRYSTAL_LIBRARY_PATH)"
$env:Path = "$env:Path;$gr\bin"
```

For MinGW-w64, keep `ucrt64\bin` ahead of GR on `PATH` to use the MSYS2 runtime DLLs.

On Linux and macOS, for an unpacked release:

```sh
export GRDIR=/path/to/gr
export CRYSTAL_LIBRARY_PATH="$GRDIR/lib:$(crystal env CRYSTAL_LIBRARY_PATH)"
export LD_LIBRARY_PATH="$GRDIR/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" # macOS: use DYLD_LIBRARY_PATH
```

#### [OpenSUSE build service](https://software.opensuse.org//download.html?project=science%3Agr-framework&package=gr) - Linux

Use the above settings with `GRDIR=/usr/gr`.

#### [Homebrew](https://formulae.brew.sh/formula/libgr) - Mac

`brew install libgr`

### GR.cr installation

Add the dependency to your `shard.yml`:

```yaml
dependencies:
  gr:
    github: crystal-data/GR.cr
```

Run `shards install`

## API Overview

- `GR::LibGR`, `GR3::LibGR3`, and `GRM::LibGRM` expose the native C functions.
- `GR`, `GR3`, and `GRM` provide Crystal arrays, return values, and resource management.

```
  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐
  │     GRM      │  │      GR      │  │      GR3     │
  │ ┌──────────┐ │  │ ┌──────────┐ │  │ ┌──────────┐ │
  │ │  LibGRM  │ │  │ │  LibGR   │ │  │ │  LibGR3  │ │
  │ └──────────┘ │  │ └──────────┘ │  │ └──────────┘ │
  └──────────────┘  └──────────────┘  └──────────────┘
```

The GRM helpers use GRM for plot creation, layout, and rendering. Use `GRM::Args` to pass native GRM arguments directly.

## Quick Start

### Simple Line Plot

```crystal
require "grm"

x = [1.0, 2.0, 3.0, 4.0, 5.0]
y = [1.0, 4.0, 9.0, 16.0, 25.0]

# High-level API
GRM.plot(x, y, title: "My Plot")

# Object-oriented API
plot = GRM::Plot.new
  .data(x, y)
  .color("red")
  .title("My Plot")
  .xlabel("X")
  .ylabel("Y")

plot.show
plot.save("output.png")
```

### Plot Types

```crystal
require "grm"

x = [1, 2, 3, 4, 5]
y = [2, 4, 6, 8, 10]

GRM.plot(x, y, title: "Line Plot")
GRM.scatter(x, y, title: "Scatter Plot")
GRM.barplot(x, y, title: "Bar Chart")
GRM.histogram([1, 2, 2, 3, 3, 3, 4, 4, 5], title: "Histogram")
```

### 3D Surface Plot

```crystal
require "grm"

x = [1.0, 2.0, 3.0]
y = [1.0, 2.0, 3.0]
z = [
  [1.0, 4.0, 9.0],
  [2.0, 8.0, 18.0],
  [3.0, 12.0, 27.0]
]

plot = GRM::Plot.new
  .data2d(x, y, z)
  .surface
  .title("3D Surface")

plot.show
```

### Multiple Plots

```crystal
require "grm"

figure = GRM::Figure.new(columns: 2).size(900, 450)
  .add_plot(&.data([1, 2, 3], [1, 4, 9]).title("Growth"))
  .add_plot(&.data([1, 2, 3], [3, 1, 2]).scatter.title("Measurements"))

figure.save("comparison.svg", export_xml: true)
```

`GRM::Plot#options` accepts native GRM keys such as `x_lim: {0.0, 4.0}`,
`x_grid: false`, and `colormap: 44`.
`Plot#to_json` and `Figure#to_json` serialize the current data and options for that object.

### Supported Plot Types

- Cartesian plots include line, scatter, bar, histogram, stem, stairs, hexbin, shade, and pie.
- Heatmaps support Cartesian and polar coordinates, including nonuniform grids.
- 3D and scalar-field plots include wireframe, surface, contour, filled contour, triangular
  contour and surface, 3D line and scatter, volume, isosurface, and image display.
- GRM exports plot images, HTML, and JSON. Use `save` for image files and `to_html` or
  `to_json` for strings.

Matrices passed to `data2d` are indexed by row and column, with x varying
fastest. Use `edges: true` for cell boundaries. GRM's polar heatmap renderer
uses one angle and radius per cell, so the wrapper converts polar boundaries
to cell centers.

## GR3 Voxel Grids

Nested arrays passed to `GR3` and `GRM` volume helpers are indexed as
`grid[x][y][z]`. GR3 slice and triangulation helpers accept integer UInt16
intensities or floating-point samples in `0.0..1.0`. They take optional
`step:` and `offset:` vectors in x, y, z order.

```crystal
require "gr3"

grid = Array.new(4) { |x| Array.new(3) { Array.new(2, x / 3.0) } }

GR3.init
begin
  GR3.cameralookat(3, 3, 3, 0, 0, 0, 0, 0, 1)
  GR3.drawslicemeshes(grid, x: 0.5, z: 0.25)
  GR3.export("slices.png", 640, 480)
ensure
  GR3.terminate
end
```

The `create*slicemesh` and `createisosurfacemesh` methods return mesh IDs
that the caller releases with `GR3.deletemesh`. The direct GR3 and GRM
`isosurface` rendering calls require a cubic grid. Use
`GR3.createisosurfacemesh` and `GR3.drawmesh` for rectangular grids.

See the [examples directory](examples) for GR, GR3, and GRM usage.

## Development

Low-level bindings are automatically generated by [crystal_lib](https://github.com/crystal-lang/crystal_lib).

GR.cr is a library under development, so even small improvements like fixing typos are welcome! Please feel free to send us your PR.
The author is not familiar with Crystal, so it may be written in an inefficient way, and you may be able to fix it.

Run `crystal spec` with GR installed and `ameba` to check the code.

- Use [GR.rb](https://github.com/red-data-tools/GR.rb) and the GR headers as references for bindings.
- Report bugs
- Fix bugs and submit pull requests
- Write, clarify, or fix documentation
- Suggest or add new features

## Acknowledgements

We would like to thank Josef Heinen, the creator of [GR](https://github.com/sciapp/gr) and [GR.jl](https://github.com/jheinen/GR.jl), Florian Rhiem, the creator of [python-gr](https://github.com/sciapp/python-gr), and all [GR](https://github.com/sciapp/gr) developers.
