# Render a Clifford attractor as a point-density raster.
require "../src/gr"

n = 1_000_000
x = Array(Float64).new(n)
y = Array(Float64).new(n)

px = py = 0.0
a, b, c, d = -1.3, -1.3, -1.8, -1.9
angle_step = 0.007
angle = angle_step

n.times do
  px, py = {
    (Math.sin(a * py) + c * Math.cos(a * px)) * Math.cos(angle),
    (Math.sin(b * px) + d * Math.cos(b * py)) * Math.cos(angle),
  }
  x << px
  y << py
  angle += angle_step
end

GR.setviewport(0, 1, 0, 1)
GR.setwindow(-3, 3, -3, 3)
GR.setcolormap(GR::COLORMAP_BLUESCALE)
GR.shadepoints(x, y, dims: {480, 480}, xform: GR::XFORM_EQUALIZED)
GR.updatews

STDIN.gets if STDIN.tty?
