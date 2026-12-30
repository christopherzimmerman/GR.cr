require "./spec_helper"
require "../src/gr3"

describe GR3 do
  it "reads an error description from the native library" do
    GR3.geterrorstring(GR3::ERROR_NONE).should eq("GR3_ERROR_NONE")
  end

  it "passes the molecule bond color as an RGB pointer" do
    GR3.init
    begin
      positions = [0_f32, 0_f32, 0_f32, 1_f32, 0_f32, 0_f32]
      colors = [1_f32, 0_f32, 0_f32, 0_f32, 0_f32, 1_f32]
      bond_color = StaticArray[0.5_f32, 0.5_f32, 0.5_f32]
      GR3.drawmolecule(2, positions, colors, [0.4_f32, 0.4_f32], 0.1_f32, bond_color, 0.3_f32)
    ensure
      GR3.terminate
    end
  end

  it "packs initialization attributes and reads camera and light state without output pointers" do
    expect_raises(ArgumentError) { GR3.init([GR3::IA_FRAMEBUFFER_WIDTH]) }
    GR3.init([GR3::IA_FRAMEBUFFER_WIDTH, 32, GR3::IA_FRAMEBUFFER_HEIGHT, 32, GR3::IA_NUM_THREADS, 1])
    GR3.setcameraprojectionparameters(45, 1, 20)
    GR3.getcameraprojectionparameters.should eq({45_f32, 1_f32, 20_f32})
    GR3.setlightsources(1, [[1, 0, 0]], [[0.25, 0.5, 1]])
    GR3.getlightsources.should eq({[1_f32, 0_f32, 0_f32], [0.25_f32, 0.5_f32, 1_f32]})
    GR3.setlightparameters(0.5, 0.25, 0.5, 8)
    GR3.getlightparameters.should eq({0.5_f32, 0.25_f32, 0.5_f32, 8_f32})
    GR3.setclipping(-1, 1, -2, 2, -3, 3)
    GR3.getclipping.should eq({-1_f32, 1_f32, -2_f32, 2_f32, -3_f32, 3_f32})
    GR3.getviewmatrix.size.should eq(16)
    GR3.getalphamode.should eq(GR3::TRANSPARENCY_OPAQUE)
    GR3.geterror.should eq({0, 0, nil})
  ensure
    GR3.terminate
  end

  it "copies Crystal-managed meshes and rejects bad vertex buffers" do
    GR3.init
    vertices = [[0, 0, 0], [1, 0, 0], [0, 1, 0]]
    normals = [[0, 0, 1]] * 3
    colors = [[1, 0, 0]] * 3
    expect_raises(ArgumentError) { GR3.createmesh(3, vertices, normals, [1]) }
    expect_raises(ArgumentError) { GR3.createindexedmesh(3, vertices, normals, colors, 3, [0, 1, 3]) }
    mesh = GR3.createmesh_nocopy(3, vertices, normals, colors)
    GR3.deletemesh(mesh)
    indexed = GR3.createindexedmesh_nocopy(3, vertices, normals, colors, 3, [0, 1, 2])
    GR3.deletemesh(indexed)
    surface = GR3.createsurfacemesh([0, 1, 2], [0, 1], [[0, 1, 2], [1, 2, 3]])
    GR3.deletemesh(surface)
  ensure
    GR3.terminate
  end

  it "triangulates and draws slices of a non-cubic voxel grid" do
    grid = Array.new(4) { |x| Array.new(3) { Array.new(2, x / 3.0) } }
    GR3.init([GR3::IA_NUM_THREADS, 1])
    triangles = GR3.triangulate(grid, 0.5, step: {1, 2, 3}, offset: {0, 0, 0})
    triangles.size.should eq(4)
    triangles.each do |triangle|
      triangle.vertices.each do |vertex|
        vertex.x.should be_close(1.5, 1e-3)
      end
    end
    vertices, normals, indices = GR3.triangulateindexed(grid)
    vertices.size.should eq(normals.size)
    indices.size.should eq(triangles.size * 3)
    indices.all? { |index| index < vertices.size }.should be_true
    mesh = GR3.createisosurfacemesh(grid, 0.5)
    GR3.deletemesh(mesh)
    mx, my, mz = GR3.createslicemeshes(grid, y: 1.0)
    mx.should be_nil
    mz.should be_nil
    GR3.deletemesh(my || raise "Could not create a y slice")

    GR3.cameralookat(3, 3, 3, 0, 0, 0, 0, 0, 1)
    GR3.drawslicemeshes(grid)
    GR3.drawxslicemesh(grid, 0.25)
    expect_png { |path| GR3.export(path, 64, 64) }
  ensure
    GR3.terminate
  end

  it "rejects ragged grids and unsafe native isosurface dimensions" do
    expect_raises(ArgumentError) { GR3.triangulate([[[0, 1]], [[0], [1]]]) }
    expect_raises(ArgumentError) { GR3.createslicemeshes([[[0]]]) }
    expect_raises(ArgumentError, /cubic grid/) { GR3.isosurface(Array.new(3) { [[0, 1], [0, 1]] }) }
    expect_raises(ArgumentError, /strides/) do
      GR3.isosurface(2, 2, 2, [0] * 8, 0.5, nil, [8, 2, 1])
    end
  end

  it "frames a molecule and draws its atoms, bonds, and spins" do
    GR3.init([GR3::IA_NUM_THREADS, 1])
    carbon = GR3::ATOM_NUMBERS[:C]
    oxygen = GR3::ATOM_NUMBERS["O"]
    colors = [GR3::ATOM_COLORS[carbon], GR3::ATOM_COLORS[oxygen]]
    radii = [GR3::ATOM_RADII[carbon], GR3::ATOM_RADII[oxygen]]
    GR3.drawmolecule([[0, 0, 0], [0.6, 0, 0]], colors, radii,
      spins: [[0, 0, 1], [0, 0, 1]], tilt: 30)
    expect_png { |path| GR3.export(path, 64, 64) }
    GR3.clear
    GR3.drawmolecule([0, 0, 0])
    expect_png { |path| GR3.export(path, 64, 64) }
  ensure
    GR3.terminate
  end

  it "uses the full color buffer for transparent mesh draws" do
    GR3.init([GR3::IA_NUM_THREADS, 1])
    GR3.cameralookat(0, 0, 3, 0, 0, 0, 0, 1, 0)
    GR3.setalphamode(GR3::TRANSPARENCY_TRANSMIT)
    expect_raises(ArgumentError, /colors/) { GR3.drawspheremesh(1, [0, 0, 0], [1, 0, 0], [0.5]) }
    GR3.drawspheremesh(1, [0, 0, 0], [1, 0, 0, 0.5], [0.5])
    expect_png { |path| GR3.export(path, 48, 48) }

    GR3.clear
    GR3.setalphamode(GR3::TRANSPARENCY_FILTER)
    GR3.drawcubemesh(1, [0, 0, 0], [0, 0, 1], [0, 1, 0], [1, 1, 1, 0.5, 0.5, 0.5], [1, 1, 1])
    GR3.drawmolecule([[0, 0, 0]], set_camera: false)
    GR3.getalphamode.should eq(GR3::TRANSPARENCY_FILTER)
    GR3.setlightsources(0, nil, nil)
    GR3.getlightsources.should eq({[] of Float32, [] of Float32})
  ensure
    GR3.terminate
  end
end
