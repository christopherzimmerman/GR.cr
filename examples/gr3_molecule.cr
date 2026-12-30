# Run with `crystal run examples/gr3_molecule.cr -- water.png`.
# Draw water with element colors and a bond cutoff in angstroms.
ENV["GKS_WSTYPE"] ||= "100"

require "../src/gr3"

elements = [:O, :H, :H].map { |element| GR3::ATOM_NUMBERS[element] }
colors = elements.map { |element| GR3::ATOM_COLORS[element] }
radii = elements.map { |element| GR3::ATOM_RADII[element] }
positions = [[0.0, 0.0, 0.0], [0.76, 0.59, 0.0], [-0.76, 0.59, 0.0]]

GR3.init
begin
  GR3.setbackgroundcolor(0.95, 0.95, 0.95, 1)
  GR3.drawmolecule(positions, colors, radii, bond_delta: 1.1, tilt: 25)
  GR3.export(ARGV[0]? || "water.png", 600, 600)
ensure
  GR3.terminate
end
