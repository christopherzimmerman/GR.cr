require "./atoms"

module GR3
  def drawspins(positions, directions, colors = nil, *, cone_radius = 0.4, cylinder_radius = 0.2,
                cone_height = 1.0, cylinder_height = 1.0)
    points = components(positions)
    n = component_count(points)
    vectors = components(directions, n * 3)
    channels = draw_color_size(getalphamode)
    rgb = colors ? components(colors, n * channels) : Array.new(n * channels, 1_f32)
    drawspins(n, points, vectors, rgb, cone_radius, cylinder_radius, cone_height, cylinder_height)
  end

  # Draws atomic spheres, optional bonds and optional spins. Positions can be
  # flat xyz triples or one xyz array per atom. Rotation and tilt are degrees.
  def drawmolecule(positions, colors = nil, radii = nil, *, spins = nil, bond_radius = 0.1,
                   bond_color = {0.8, 0.8, 0.8}, bond_delta = 1.0, set_camera = true, rotation = 0, tilt = 0)
    points = components(positions)
    n = component_count(points)
    return if n == 0

    rgb = colors ? components(colors, n * 3) : Array.new(n * 3, 1_f32)
    sizes = radii ? components(radii, n) : Array.new(n, 0.3_f32)
    bond_rgb = components(bond_color, 3)
    spin_vectors = components(spins, n * 3) if spins
    cutoff = bond_delta.to_f32
    cutoff = -1_f32 unless molecule_has_bonds?(points, cutoff)
    set_molecule_camera(points, sizes, rotation, tilt) if set_camera
    drawmolecule(n, points, rgb, sizes, bond_radius, bond_rgb, cutoff)
    if spin_vectors
      channels = draw_color_size(getalphamode)
      spin_colors = channels == 3 ? rgb : rgb.each_slice(3).flat_map { |color| color + Array.new(channels - 3, 1_f32) }.to_a
      drawspins(points, spin_vectors, spin_colors)
    end
  end

  private def components(data : Array(Array(T)), count = nil) forall T
    components(data.flatten, count)
  end

  private def components(data, count = nil)
    if count && data.size != count
      raise ArgumentError.new("expected #{count} components")
    end
    data.to_a.map do |value|
      component = value.to_f32
      raise ArgumentError.new("components must be finite") unless component.finite?
      component
    end
  end

  private def component_count(points)
    raise ArgumentError.new("expected xyz triples") unless points.size % 3 == 0
    points.size // 3
  end

  private BOND_NEIGHBORS = [-1, 0, 1].repeated_permutations(3).to_a

  # Avoid passing an empty cylinder batch to GR3's software renderer.
  private def molecule_has_bonds?(points, cutoff)
    return false unless cutoff.finite? && cutoff > 0 && points.size >= 6
    max_distance = cutoff ** 2 - 0.001
    return false if max_distance < 0

    cells = {} of Tuple(Int64, Int64, Int64) => Array(Tuple(Float64, Float64, Float64))
    points.each_slice(3) do |point|
      x, y, z = point[0].to_f64, point[1].to_f64, point[2].to_f64
      a, b, c = (x / cutoff).floor.to_i64, (y / cutoff).floor.to_i64, (z / cutoff).floor.to_i64
      BOND_NEIGHBORS.each do |offset|
        neighbors = cells[{a + offset[0], b + offset[1], c + offset[2]}]?
        next unless neighbors
        return true if neighbors.any? do |(other_x, other_y, other_z)|
                         (other_x - x) ** 2 + (other_y - y) ** 2 + (other_z - z) ** 2 <= max_distance
                       end
      end
      (cells[{a, b, c}] ||= [] of Tuple(Float64, Float64, Float64)) << {x, y, z}
    end
    false
  end

  private def set_molecule_camera(points, radii, rotation, tilt)
    axes = {0, 1, 2}.map do |axis|
      Array.new(radii.size) { |i| points[i * 3 + axis].to_f64 }.minmax
    end
    cx, cy, cz = axes.map { |(low, high)| (low + high) / 2 }
    extent = Math.sqrt(axes.sum { |(low, high)| ((high - low) / 2) ** 2 }) + radii.max
    extent = {extent, 0.1}.max
    distance = extent / Math.sin(Math::PI / 8) * 1.2
    phi, theta = rotation * Math::PI / 180, tilt * Math::PI / 180
    x = Math.sin(phi) * Math.sin(theta)
    y = Math.cos(phi) * Math.sin(theta)
    z = Math.cos(theta)
    setcameraprojectionparameters(45, distance - extent, distance + extent)
    cameralookat(cx + distance * x, cy + distance * y, cz + distance * z, cx, cy, cz,
      Math.sin(phi) * Math.cos(theta), Math.cos(phi) * Math.cos(theta), -Math.sin(theta))
  end
end
