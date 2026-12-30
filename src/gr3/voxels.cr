require "./libgr3"
require "../gr_common/utils"

module GR3
  include GRCommon::Utils

  # Nested voxel grids use [x][y][z] order. Integer samples are UInt16
  # intensities. Floating-point samples are scaled from 0..1 to UInt16.
  private struct VoxelGrid
    include GRCommon::Utils

    @values : Array(UInt16)
    @step : Tuple(Float64, Float64, Float64)
    @offset : Tuple(Float64, Float64, Float64)
    @shape : Tuple(Int32, Int32, Int32)

    def initialize(grid, step, offset)
      @shape = volume_shape(grid)
      unless @shape.all? { |size| size >= 2 }
        raise ArgumentError.new("expected at least two voxels on each axis")
      end
      @values = grid.flatten.map { |value| self.class.intensity(value) }
      @step, @offset = self.class.geometry(@shape, step, offset)
    end

    def self.intensity(value : Int)
      value.to_u16
    end

    def self.intensity(value : Number)
      raise ArgumentError.new("voxel values must be finite") unless value.to_f64.finite?
      (value.to_f64.clamp(0.0, 1.0) * UInt16::MAX).to_u16
    end

    def self.geometry(shape, step, offset)
      intervals = shape.map { |size| size - 1 }
      spacing = step ? vector(step) : intervals.map { |count| 2.0 / count }
      origin = offset ? vector(offset) : Tuple.new(
        -0.5 * spacing[0] * intervals[0], -0.5 * spacing[1] * intervals[1], -0.5 * spacing[2] * intervals[2])
      if !step && offset
        spacing = Tuple.new(-2 * origin[0] / intervals[0], -2 * origin[1] / intervals[1], -2 * origin[2] / intervals[2])
      end
      {spacing, origin}
    end

    private def self.vector(values)
      raise ArgumentError.new("expected three coordinates") unless values.size == 3
      result = {values[0].to_f64, values[1].to_f64, values[2].to_f64}
      raise ArgumentError.new("coordinates must be finite") unless result.all?(&.finite?)
      result
    end

    def native_args
      nx, ny, nz = @shape
      {nx.to_u32, ny.to_u32, nz.to_u32, (ny * nz).to_u32, nz.to_u32, 1_u32, *@step, *@offset}
    end

    def data
      @values
    end

    def slice_index(axis, position)
      raise ArgumentError.new("slice position must be finite") unless position.to_f64.finite?
      size = @shape[axis]
      {(position.to_f64.clamp(0.0, 1.0) * size).to_i, size - 1}.min.to_u32
    end
  end

  # Creates an isosurface mesh from `grid[x][y][z]`. The grid needs at
  # least two samples along each axis. Floating-point samples and levels
  # are scaled from `0.0..1.0`. Integer samples and levels use UInt16 units.
  #
  # `step` and `offset` are xyz vectors for voxel spacing and grid origin.
  # When both are omitted, the grid spans -1 to 1 on each axis. Call
  # `deletemesh` when you no longer need the returned mesh ID.
  def createisosurfacemesh(grid : Array(Array(Array(T))), isolevel = 0.5, *, step = nil, offset = nil) forall T
    voxels = VoxelGrid.new(grid, step, offset)
    createisosurfacemesh(voxels.data, VoxelGrid.intensity(isolevel), *voxels.native_args)
  end

  def createisosurfacemesh(grid : Array(Array(Array(T))), step, offset, isolevel) forall T
    createisosurfacemesh(grid, isolevel, step: step, offset: offset)
  end

  # Returns the isosurface triangles and their vertex normals as native
  # struct values copied into a Crystal array. The input grid, level,
  # spacing, and origin have the same meaning as in `createisosurfacemesh`.
  def triangulate(grid : Array(Array(Array(T))), isolevel = 0.5, *, step = nil, offset = nil) forall T
    voxels = VoxelGrid.new(grid, step, offset)
    triangles = Pointer(LibGR3::TriangleT).null
    begin
      count = triangulate(voxels.data, VoxelGrid.intensity(isolevel), *voxels.native_args, pointerof(triangles))
      return [] of LibGR3::TriangleT if count == 0
      Slice.new(triangles, count).to_a
    ensure
      LibGR3.free(triangles) unless triangles.null?
    end
  end

  # Returns vertices, vertex normals, and zero-based triangle indices.
  def triangulateindexed(grid : Array(Array(Array(T))), isolevel = 0.5, *, step = nil, offset = nil) forall T
    voxels = VoxelGrid.new(grid, step, offset)
    vertices = normals = Pointer(LibGR3::CoordT).null
    indices = Pointer(UInt32).null
    vertex_count = index_count = 0_u32
    begin
      triangulateindexed(voxels.data, VoxelGrid.intensity(isolevel), *voxels.native_args,
        pointerof(vertex_count), pointerof(vertices), pointerof(normals), pointerof(index_count), pointerof(indices))
      {Slice.new(vertices, vertex_count).to_a, Slice.new(normals, vertex_count).to_a, Slice.new(indices, index_count).to_a}
    ensure
      LibGR3.free(vertices) unless vertices.null?
      LibGR3.free(normals) unless normals.null?
      LibGR3.free(indices) unless indices.null?
    end
  end

  # Draws a cubic floating-point grid using GR3's native isosurface renderer.
  def isosurface(grid : Array(Array(Array(T))), isovalue = 0.5, color = {1.0, 1.0, 1.0}, strides = nil) forall T
    nx, ny, nz = volume_shape(grid)
    isosurface(nx, ny, nz, grid.flatten, isovalue, color, strides)
  end

  # Renders a volume using GR3 and returns the colormap limits.
  def volume(grid : Array(Array(Array(T))), algorithm = VOLUME_MIP) forall T
    raise ArgumentError.new("unknown volume algorithm") unless algorithm.in?(VOLUME_EMISSION, VOLUME_ABSORPTION, VOLUME_MIP)
    nx, ny, nz = volume_shape(grid)
    values = volume_x_fastest(grid, nx, ny, nz)
    dmin = dmax = -1.0
    volume(nx, ny, nz, values, algorithm, pointerof(dmin), pointerof(dmax))
    {dmin, dmax}
  end

  {% for axis, i in [:x, :y, :z] %}
    def create{{ axis.id }}slicemesh(grid : Array(Array(Array(T))), position = 0.5, *, step = nil, offset = nil) forall T
      voxels = VoxelGrid.new(grid, step, offset)
      create{{ axis.id }}slicemesh(voxels.data, voxels.slice_index({{ i }}, position), *voxels.native_args)
    end

    def draw{{ axis.id }}slicemesh(grid : Array(Array(Array(T))), position = 0.5, *, step = nil, offset = nil,
                                translation = {0.0, 0.0, 0.0}, direction = {0.0, 0.0, 1.0}, up = {0.0, 1.0, 0.0},
                                color = {1.0, 1.0, 1.0}, scale = {1.0, 1.0, 1.0}) forall T
      mesh = create{{ axis.id }}slicemesh(grid, position, step: step, offset: offset)
      begin
        drawmesh(mesh, 1, translation, direction, up, color, scale)
      ensure
        deletemesh(mesh)
      end
    end
  {% end %}

  # Returns `{x_mesh, y_mesh, z_mesh}`, using `nil` for unrequested slices.
  # Each position is a fraction of the grid along its axis, clamped to
  # `0.0..1.0`. With all positions omitted, creates three midpoint slices.
  # Release each returned mesh ID with `deletemesh`.
  def createslicemeshes(grid : Array(Array(Array(T))), *, x : Number? = nil, y : Number? = nil, z : Number? = nil,
                        step = nil, offset = nil) forall T
    x = y = z = 0.5 if x.nil? && y.nil? && z.nil?
    voxels = VoxelGrid.new(grid, step, offset)
    mx = my = mz = nil
    begin
      mx = createxslicemesh(voxels.data, voxels.slice_index(0, x), *voxels.native_args) if x
      my = createyslicemesh(voxels.data, voxels.slice_index(1, y), *voxels.native_args) if y
      mz = createzslicemesh(voxels.data, voxels.slice_index(2, z), *voxels.native_args) if z
      {mx, my, mz}
    rescue ex
      {mx, my, mz}.each { |mesh| deletemesh(mesh) if mesh }
      raise ex
    end
  end

  # Adds slices to the draw list and releases their temporary mesh IDs.
  # The x, y and z positions are fractions of the grid along each axis.
  # With all positions omitted, draws the three midpoint slices.
  def drawslicemeshes(grid : Array(Array(Array(T))), *, x : Number? = nil, y : Number? = nil, z : Number? = nil,
                      step = nil, offset = nil, translation = {0.0, 0.0, 0.0}, direction = {0.0, 0.0, 1.0},
                      up = {0.0, 1.0, 0.0}, color = {1.0, 1.0, 1.0}, scale = {1.0, 1.0, 1.0}) forall T
    meshes = createslicemeshes(grid, x: x, y: y, z: z, step: step, offset: offset)
    begin
      meshes.each { |mesh| drawmesh(mesh, 1, translation, direction, up, color, scale) if mesh }
    ensure
      meshes.each { |mesh| deletemesh(mesh) if mesh }
    end
  end
end
