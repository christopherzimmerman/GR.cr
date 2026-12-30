# Run with `crystal run examples/gr3.cr -- slices.png`.
# Draw perpendicular slices through a non-cubic volume.
ENV["GKS_WSTYPE"] ||= "100"

require "../src/gr"
require "../src/gr3"

nx, ny, nz = 40, 32, 24
grid = Array.new(nx) do |i|
  x = 2.0 * i / (nx - 1) - 1
  Array.new(ny) do |j|
    y = 2.0 * j / (ny - 1) - 1
    Array.new(nz) do |k|
      z = 2.0 * k / (nz - 1) - 1
      Math.exp(-3 * (x ** 2 + y ** 2 + z ** 2))
    end
  end
end

GR3.init
begin
  # Slice meshes sample the active GR colormap.
  GR.setcolormap(GR::COLORMAP_VIRIDIS)
  GR3.setbackgroundcolor(1, 1, 1, 1)
  GR3.cameralookat(3, 3, 3, 0, 0, 0, 0, 0, 1)
  # Fractional slice positions along x and z. The helper frees the mesh IDs.
  GR3.drawslicemeshes(grid, x: 0.5, z: 0.35)
  GR3.export(ARGV[0]? || "slices.png", 640, 480)
ensure
  GR3.terminate
end
