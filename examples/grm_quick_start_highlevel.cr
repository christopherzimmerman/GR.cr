# Run with `crystal run examples/grm_quick_start_highlevel.cr -- plots.svg`.
# Build a multi-panel figure and include the GRM graphics tree in the SVG.
ENV["GKS_WSTYPE"] ||= "100"

require "../src/grm"

x = Array.new(101) { |i| i * Math::PI / 50 }
signal = x.map { |angle| Math.sin(angle) }

# One row per y interval and one column per x interval.
x_edges = [0.0, 0.5, 2.0, 4.0]
y_edges = [0.0, 1.0, 3.0]
values = [[1, 2, 4], [3, 6, 5]]

line = GRM::Plot.new.data(x, signal).title("Sine wave")
  .xlabel("Angle (rad)").ylabel("Amplitude").color("blue")
heatmap = GRM::Plot.new.data2d(x_edges, y_edges, values, edges: true)
  .nonuniform_heatmap.title("Unevenly spaced cells").options(colormap: 44)

begin
  GRM::Figure.new(columns: 2).size(900, 450).add_plot(line).add_plot(heatmap)
    .save(ARGV[0]? || "plots.svg", export_xml: true)
ensure
  GRM.finalize
end
