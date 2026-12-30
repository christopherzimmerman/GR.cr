# Draw indexed colors in a Cartesian cell array.
require "../src/gr"

cells = 5
lower_edge = -0.5
upper_edge = cells - 0.5
GR.setviewport(0.1, 0.8, 0.2, 0.9)
GR.setwindow(lower_edge, upper_edge, lower_edge, upper_edge)
GR.axes(1, 1, -0.5, -0.5, 1, 1, -0.01)
GR.setcolormap(GR::COLORMAP_TEMPERATURE)

# GR stores one row per y coordinate with x varying fastest.
colors = Array.new(cells * cells) { |i| 1000 + 255 * i // (cells * cells - 1) }

GR.cellarray(lower_edge, upper_edge, lower_edge, upper_edge, cells, cells, colors)
GR.setviewport(0.825, 0.85, 0.2, 0.9)
GR.colorbar
GR.updatews

STDIN.gets if STDIN.tty?
