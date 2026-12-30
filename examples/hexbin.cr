# Run with `crystal run examples/hexbin.cr -- hexbin.png`.
# Use the first hexbin pass to read the peak count before drawing.
ENV["GKS_WSTYPE"] ||= "100"

require "../src/gr"

rng = Random.new(42)
points = Array.new(10_000) do
  radius = Math.sqrt(-2 * Math.log(1 - rng.rand))
  angle = 2 * Math::PI * rng.rand
  {radius * Math.cos(angle), radius * Math.sin(angle)}
end
x = points.map(&.[0])
y = points.map(&.[1])
bins = 40

GR.beginprint(ARGV[0]? || "hexbin.png") do
  GR.setwindow(-4, 4, -4, 4)
  GR.setviewport(0.1, 0.8, 0.15, 0.9)
  GR.setcolormap(GR::COLORMAP_VIRIDIS)

  context = GR.hexbin_2pass(x, y, bins) || raise "Could not compute hexbin counts"
  peak_count = context.value.cntmax
  GR.hexbin_2pass(x, y, bins, context)
  puts "Peak bin count: #{peak_count}"

  GR.axes(1, 1, -4, -4, 2, 2, -0.01)
  GR.setviewport(0.825, 0.85, 0.15, 0.9)
  GR.colorbar
end
