# Run with `crystal run examples/grm_quick_start.cr -- sine.png`.
# A managed Args container passes native GRM keys directly.
ENV["GKS_WSTYPE"] ||= "100"

require "../src/grm"

x = Array.new(101) { |i| i * Math::PI / 50 }
args = GRM::Args.new(
  kind: "line",
  x: x,
  y: x.map { |angle| Math.sin(angle) },
  title: "Sine wave",
  x_label: "Angle (rad)",
  y_label: "Amplitude",
)

begin
  GRM.merge(args)
  GRM.export(ARGV[0]? || "sine.png")
ensure
  args.delete
  GRM.finalize
end
