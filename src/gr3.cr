require "./gr_common/config.cr"
require "./gr_common/exceptions"
require "./gr3/libgr3"
require "./gr3/voxels"
require "./gr3/molecule"
require "./gr/constants"
require "./gr_common/utils"

# Builds and renders 3D scenes. The draw list holds instances of GR3
# meshes until `clear` or `terminate`. Use `export` to render the list
# to a file or `getimage` to read the rendered pixels.
module GR3
  include GRCommon::Utils
  extend self

  ERROR_MUTEX = Mutex.new

  class Error < GRCommon::GRError
  end

  IA_END_OF_LIST        = 0
  IA_FRAMEBUFFER_WIDTH  = 1
  IA_FRAMEBUFFER_HEIGHT = 2
  IA_NUM_THREADS        = 3

  ERROR_NONE                   =  0
  ERROR_INVALID_VALUE          =  1
  ERROR_INVALID_ATTRIBUTE      =  2
  ERROR_INIT_FAILED            =  3
  ERROR_OPENGL_ERR             =  4
  ERROR_OUT_OF_MEM             =  5
  ERROR_NOT_INITIALIZED        =  6
  ERROR_CAMERA_NOT_INITIALIZED =  7
  ERROR_UNKNOWN_FILE_EXTENSION =  8
  ERROR_CANNOT_OPEN_FILE       =  9
  ERROR_EXPORT                 = 10

  QUALITY_OPENGL_NO_SSAA  =  0
  QUALITY_OPENGL_2X_SSAA  =  2
  QUALITY_OPENGL_4X_SSAA  =  4
  QUALITY_OPENGL_8X_SSAA  =  8
  QUALITY_OPENGL_16X_SSAA = 16
  QUALITY_POVRAY_NO_SSAA  =  1
  QUALITY_POVRAY_2X_SSAA  =  3
  QUALITY_POVRAY_4X_SSAA  =  5
  QUALITY_POVRAY_8X_SSAA  =  9
  QUALITY_POVRAY_16X_SSAA = 17

  DRAWABLE_OPENGL = 1
  DRAWABLE_GKS    = 2

  PROJECTION_PERSPECTIVE  = 0
  PROJECTION_PARALLEL     = 1
  PROJECTION_ORTHOGRAPHIC = 2

  TRANSPARENCY_OPAQUE   = 0
  TRANSPARENCY_TRANSMIT = 1
  TRANSPARENCY_FILTER   = 2

  SURFACE_DEFAULT     =  0
  SURFACE_NORMALS     =  1
  SURFACE_FLAT        =  2
  SURFACE_GRTRANSFORM =  4
  SURFACE_GRCOLOR     =  8
  SURFACE_GRZSHADED   = 16

  VOLUME_EMISSION   = 0
  VOLUME_ABSORPTION = 1
  VOLUME_MIP        = 2

  ERROR_MESSAGES = [
    "none",
    "invalid value",
    "invalid attribute",
    "init failed",
    "OpenGL error",
    "out of memory",
    "not initialized",
    "camera not initialized",
    "unknown file extension",
    "cannot open file",
    "export failed",
  ]

  def check_error!(clear = 1)
    line = uninitialized Int32
    file = Pointer(LibC::Char).null
    error_code = LibGR3.geterror(clear, pointerof(line), pointerof(file))
    return if error_code == 0

    file_name = file.null? ? "unknown" : String.new(file)
    message = error_message(error_code)
    raise Error.new("GR3 error (#{file_name}, l. #{line}): #{message}")
  end

  def with_error_check(&)
    ERROR_MUTEX.synchronize do
      result = yield
      check_error!
      result
    end
  end

  # Native pointers must point to an attribute list terminated by IA_END_OF_LIST.
  def init(attrib_list : Pointer(Int32)? = nil)
    with_error_check { LibGR3.init(attrib_list || Pointer(Int32).null) }
  end

  # Initializes GR3 with a flat list of attribute/value pairs. An explicit
  # `IA_END_OF_LIST` terminator is optional for Crystal arrays.
  def init(attributes)
    entries = attributes.map(&.to_i32).to_a
    entries.pop if entries.size.odd? && entries.last == IA_END_OF_LIST
    raise ArgumentError.new("expected GR3 attribute/value pairs") if entries.size.odd?
    entries.each_slice(2) do |pair|
      raise ArgumentError.new("unexpected GR3 attribute terminator") if pair[0] == IA_END_OF_LIST
    end
    entries << IA_END_OF_LIST
    init(entries.to_unsafe)
  end

  # Releases the GR3 context, including its draw list and native meshes.
  def terminate
    with_error_check { LibGR3.terminate }
  end

  def free(pointer)
    with_error_check { LibGR3.free(pointer) }
  end

  # Returns `{code, line, file}` for the most recent native error.
  # Use `clear: false` to inspect it without clearing it.
  def geterror(clear : Bool = true)
    line = 0
    file = Pointer(LibC::Char).null
    ERROR_MUTEX.synchronize do
      code = geterror(clear ? 1 : 0, pointerof(line), pointerof(file))
      {code, line, file.null? ? nil : String.new(file)}
    end
  end

  def geterror(clear, line, file)
    LibGR3.geterror(clear, line, file)
  end

  def geterrorstring(error)
    String.new(LibGR3.geterrorstring(error))
  end

  def getrenderpathstring
    with_error_check { String.new(LibGR3.getrenderpathstring) }
  end

  def setlogcallback(log_func)
    with_error_check { LibGR3.setlogcallback(log_func) }
  end

  # Removes all objects from the draw list. Meshes still owned by the
  # caller can be reused.
  def clear
    with_error_check { LibGR3.clear }
  end

  def usecurrentframebuffer
    with_error_check { LibGR3.usecurrentframebuffer }
  end

  def useframebuffer(framebuffer)
    with_error_check { LibGR3.useframebuffer(framebuffer) }
  end

  def getimage(width, height, use_alpha, pixels)
    with_error_check { LibGR3.getimage(width, height, use_alpha, pixels) }
  end

  # Renders the current draw list into a byte slice. Each pixel is RGB
  # when `use_alpha` is false and RGBA when it is true.
  def getimage(width, height, use_alpha = true)
    raise ArgumentError.new("invalid image dimensions") unless width > 0 && height > 0
    bpp = use_alpha ? 4 : 3
    pixels = Bytes.new(width * height * bpp)
    with_error_check { LibGR3.getimage(width, height, use_alpha ? 1 : 0, pixels.to_unsafe) }
    pixels
  end

  def drawimage(xmin, xmax, ymin, ymax, width, height, drawable_type)
    with_error_check { LibGR3.drawimage(xmin, xmax, ymin, ymax, width, height, drawable_type) }
  end

  # GR3 takes ownership of pointers allocated by its C runtime.
  def createmesh_nocopy(n, vertices : Float32*, normals : Float32*, colors : Float32*)
    mesh_ptr = uninitialized Int32
    with_error_check { LibGR3.createmesh_nocopy(pointerof(mesh_ptr), n, vertices, normals, colors) }
    mesh_ptr
  end

  # Crystal-managed buffers must be copied before GR3 retains the mesh.
  def createmesh_nocopy(n, vertices, normals, colors)
    createmesh(n, vertices, normals, colors)
  end

  # Creates a mesh from `n` vertices. Positions, normals, and RGB colors
  # each contain three components per vertex. Call `deletemesh` when
  # you no longer need the returned mesh ID.
  def createmesh(n, vertices, normals, colors)
    vertices, normals, colors = mesh_buffers(n, vertices, normals, colors)
    mesh_ptr = uninitialized Int32
    with_error_check { LibGR3.createmesh(pointerof(mesh_ptr), n, vertices, normals, colors) }
    mesh_ptr
  end

  # Creates a mesh from vertex attributes and zero-based triangle indices.
  # Each consecutive triple of indices describes one triangle.
  def createindexedmesh(number_of_vertices, vertices, normals, colors,
                        number_of_indices, indices)
    vertices, normals, colors = mesh_buffers(number_of_vertices, vertices, normals, colors)
    indices = mesh_indices(indices, number_of_indices, number_of_vertices)
    mesh_ptr = uninitialized Int32
    with_error_check do
      LibGR3.createindexedmesh(pointerof(mesh_ptr), number_of_vertices, vertices,
        normals, colors, number_of_indices, indices)
    end
    mesh_ptr
  end

  # GR3 takes ownership of pointers allocated by its C runtime.
  def createindexedmesh_nocopy(number_of_vertices, vertices : Float32*, normals : Float32*, colors : Float32*,
                               number_of_indices, indices : Int32*)
    mesh_ptr = uninitialized Int32
    with_error_check do
      LibGR3.createindexedmesh_nocopy(pointerof(mesh_ptr), number_of_vertices, vertices,
        normals, colors, number_of_indices, indices)
    end
    mesh_ptr
  end

  def createindexedmesh_nocopy(number_of_vertices, vertices, normals, colors, number_of_indices, indices)
    createindexedmesh(number_of_vertices, vertices, normals, colors, number_of_indices, indices)
  end

  # Adds `n` instances of a mesh. Each instance has an xyz position,
  # forward direction, up direction, and scale. Its color is RGB in
  # `TRANSPARENCY_OPAQUE` mode, RGB plus one alpha value in
  # `TRANSPARENCY_TRANSMIT` mode, or RGB plus three alpha values in
  # `TRANSPARENCY_FILTER` mode.
  def drawmesh(mesh, n, positions, directions, ups, colors, scales)
    positions = float_buffer(positions, n * 3, "positions")
    directions = float_buffer(directions, n * 3, "directions")
    ups = float_buffer(ups, n * 3, "ups")
    scales = float_buffer(scales, n * 3, "scales")
    with_error_check do
      color_data = draw_color_buffer(colors, n)
      LibGR3.drawmesh(mesh, n, positions, directions, ups, color_data, scales)
    end
  end

  def drawmesh_grlike(mesh, n, positions, directions, ups, colors, scales)
    positions = float_buffer(positions, n * 3, "positions")
    directions = float_buffer(directions, n * 3, "directions")
    ups = float_buffer(ups, n * 3, "ups")
    scales = float_buffer(scales, n * 3, "scales")
    with_error_check do
      color_data = draw_color_buffer(colors, n)
      LibGR3.drawmesh_grlike(mesh, n, positions, directions, ups, color_data, scales)
    end
  end

  # Releases the caller's reference to a mesh. Instances already in the
  # draw list retain their references until `clear` or `terminate`.
  def deletemesh(mesh)
    with_error_check { LibGR3.deletemesh(mesh) }
  end

  def drawconemesh(n, positions, directions, colors, radii, lengths)
    positions = float_buffer(positions, n * 3, "positions")
    directions = float_buffer(directions, n * 3, "directions")
    radii = float_buffer(radii, n, "radii")
    lengths = float_buffer(lengths, n, "lengths")
    with_error_check do
      color_data = draw_color_buffer(colors, n)
      LibGR3.drawconemesh(n, positions, directions, color_data, radii, lengths)
    end
  end

  def drawcylindermesh(n, positions, directions, colors, radii, lengths)
    positions = float_buffer(positions, n * 3, "positions")
    directions = float_buffer(directions, n * 3, "directions")
    radii = float_buffer(radii, n, "radii")
    lengths = float_buffer(lengths, n, "lengths")
    with_error_check do
      color_data = draw_color_buffer(colors, n)
      LibGR3.drawcylindermesh(n, positions, directions, color_data, radii, lengths)
    end
  end

  def drawspheremesh(n, positions, colors, radii)
    positions = float_buffer(positions, n * 3, "positions")
    radii = float_buffer(radii, n, "radii")
    with_error_check do
      color_data = draw_color_buffer(colors, n)
      LibGR3.drawspheremesh(n, positions, color_data, radii)
    end
  end

  def drawcubemesh(n, positions, directions, ups, colors, scales)
    positions = float_buffer(positions, n * 3, "positions")
    directions = float_buffer(directions, n * 3, "directions")
    ups = float_buffer(ups, n * 3, "ups")
    scales = float_buffer(scales, n * 3, "scales")
    with_error_check do
      color_data = draw_color_buffer(colors, n)
      LibGR3.drawcubemesh(n, positions, directions, ups, color_data, scales)
    end
  end

  def cameralookat(camera_x, camera_y, camera_z, center_x, center_y, center_z,
                   up_x, up_y, up_z)
    with_error_check do
      LibGR3.cameralookat(camera_x, camera_y, camera_z, center_x, center_y, center_z,
        up_x, up_y, up_z)
    end
  end

  def setcameraprojectionparameters(vertical_field_of_view, znear, zfar)
    with_error_check { LibGR3.setcameraprojectionparameters(vertical_field_of_view, znear, zfar) }
  end

  # Returns `{vertical_field_of_view, near_plane, far_plane}`. The field
  # of view is in degrees.
  def getcameraprojectionparameters
    vfov = znear = zfar = 0_f32
    getcameraprojectionparameters(pointerof(vfov), pointerof(znear), pointerof(zfar))
    {vfov, znear, zfar}
  end

  def getcameraprojectionparameters(vfov, znear, zfar)
    with_error_check { LibGR3.getcameraprojectionparameters(vfov, znear, zfar) }
  end

  def setlightdirection(x, y, z)
    with_error_check { LibGR3.setlightdirection(x, y, z) }
  end

  def setbackgroundcolor(red, green, blue, alpha)
    with_error_check { LibGR3.setbackgroundcolor(red, green, blue, alpha) }
  end

  # Returns `{directions, colors}` for up to the requested number of lights.
  # Both arrays are flat with three components per light.
  def getlightsources(max_num_lights = 16)
    raise ArgumentError.new("maximum light count must be non-negative") if max_num_lights < 0
    return {[] of Float32, [] of Float32} if max_num_lights == 0

    positions = Array(Float32).new(max_num_lights * 3, 0_f32)
    colors = Array(Float32).new(max_num_lights * 3, 0_f32)
    count = getlightsources(max_num_lights, positions, colors)
    {positions.first(count * 3), colors.first(count * 3)}
  end

  def getlightsources(max_num_lights, positions, colors)
    with_error_check { LibGR3.getlightsources(max_num_lights, positions, colors) }
  end

  def setlightsources(num_lights, positions, colors)
    raise ArgumentError.new("light count must be non-negative") if num_lights < 0
    if num_lights == 0
      return with_error_check { LibGR3.setlightsources(0, nil, nil) }
    end
    positions = float_buffer(positions, num_lights * 3, "positions")
    colors = float_buffer(colors, num_lights * 3, "colors")
    with_error_check { LibGR3.setlightsources(num_lights, positions, colors) }
  end

  def setlightparameters(ambient, diffuse, specular, specular_power)
    with_error_check { LibGR3.setlightparameters(ambient, diffuse, specular, specular_power) }
  end

  def getlightparameters
    ambient = diffuse = specular = power = 0_f32
    getlightparameters(pointerof(ambient), pointerof(diffuse), pointerof(specular), pointerof(power))
    {ambient, diffuse, specular, power}
  end

  def getlightparameters(ambient, diffuse, specular, specular_power)
    with_error_check { LibGR3.getlightparameters(ambient, diffuse, specular, specular_power) }
  end

  def setdefaultlightparameters
    with_error_check { LibGR3.setdefaultlightparameters }
  end

  def setquality(quality)
    with_error_check { LibGR3.setquality(quality) }
  end

  # Renders the draw list to a file. The filename extension selects the
  # format, and the width and height are in pixels.
  def export(filename, width, height)
    with_error_check { LibGR3.export(filename, width, height) }
  end

  def save(filename, width, height)
    export(filename, width, height)
    ext = File.extname(filename).downcase
    case ext
    when ".png"
      File.read(filename).to_slice
    when ".html"
      "<iframe src=\"files/#{filename}\" width=#{width} height=#{height}></iframe>"
    end
  end

  def setobjectid(id)
    with_error_check { LibGR3.setobjectid(id) }
  end

  def selectid(x, y, width, height)
    id = 0
    selectid(x, y, width, height, pointerof(id))
    id
  end

  def selectid(x, y, width, height, selection_id)
    with_error_check { LibGR3.selectid(x, y, width, height, selection_id) }
  end

  def getprojectiontype
    with_error_check { LibGR3.getprojectiontype }
  end

  def setprojectiontype(type)
    with_error_check { LibGR3.setprojectiontype(type) }
  end

  def setorthographicprojection(left, right, bottom, top, znear, zfar)
    with_error_check { LibGR3.setorthographicprojection(left, right, bottom, top, znear, zfar) }
  end

  # Returns the column-major 4 by 4 view matrix as a flat static array.
  def getviewmatrix
    matrix = StaticArray(Float32, 16).new(0_f32)
    getviewmatrix(matrix)
    matrix
  end

  def getviewmatrix(m)
    with_error_check { LibGR3.getviewmatrix(m) }
  end

  def setviewmatrix(m)
    with_error_check { LibGR3.setviewmatrix(float_buffer(m, 16, "matrix")) }
  end

  def createheightmapmesh(heightmap, num_columns, num_rows)
    heightmap = heightmap_buffer(heightmap, num_columns, num_rows)
    with_error_check { LibGR3.createheightmapmesh(heightmap, num_columns, num_rows) }
  end

  def drawheightmap(heightmap, num_columns, num_rows, positions, scales)
    heightmap = heightmap_buffer(heightmap, num_columns, num_rows)
    positions = float_buffer(positions, 3, "positions")
    scales = float_buffer(scales, 3, "scales")
    with_error_check { LibGR3.drawheightmap(heightmap, num_columns, num_rows, positions, scales) }
  end

  def createsurfacemesh(x, y, z, option = SURFACE_DEFAULT)
    createsurfacemesh(x.size, y.size, x, y, z, option)
  end

  def createsurfacemesh(nx, ny, px, py, pz, option = SURFACE_DEFAULT)
    px, py, pz = surface_buffers(nx, ny, px, py, pz)
    mesh_ptr = uninitialized Int32
    with_error_check { LibGR3.createsurfacemesh(pointerof(mesh_ptr), nx, ny, px, py, pz, option) }
    mesh_ptr
  end

  def createsurface3dmesh(ncols, nrows, px, py, pz)
    px, py, pz = surface3d_buffers(ncols, nrows, px, py, pz)
    mesh_ptr = uninitialized Int32
    with_error_check { LibGR3.createsurface3dmesh(pointerof(mesh_ptr), ncols, nrows, px, py, pz) }
    mesh_ptr
  end

  def drawsurface(mesh)
    with_error_check { LibGR3.drawsurface(mesh) }
  end

  def surface(x, y, z, option)
    surface(x.size, y.size, x, y, z, option)
  end

  def surface(nx, ny, px, py, pz, option)
    px, py, pz = if option == GR::OPTION_3D_MESH
                   surface3d_buffers(nx, ny, px, py, pz)
                 else
                   surface_buffers(nx, ny, px, py, pz)
                 end
    with_error_check { LibGR3.surface(nx, ny, px, py, pz, option) }
  end

  def setsurfaceoption(option)
    with_error_check { LibGR3.setsurfaceoption(option) }
  end

  def getsurfaceoption
    with_error_check { LibGR3.getsurfaceoption }
  end

  def triangulate(data, isolevel, dim_x, dim_y, dim_z, stride_x, stride_y,
                  stride_z, step_x, step_y, step_z, offset_x, offset_y, offset_z,
                  triangles_p)
    with_error_check do
      LibGR3.triangulate(data, isolevel, dim_x, dim_y, dim_z, stride_x, stride_y,
        stride_z, step_x, step_y, step_z, offset_x, offset_y, offset_z,
        triangles_p)
    end
  end

  def triangulateindexed(data, isolevel, dim_x, dim_y, dim_z, stride_x, stride_y,
                         stride_z, step_x, step_y, step_z, offset_x, offset_y, offset_z,
                         num_vertices, vertices, normals, num_indices, indices)
    with_error_check do
      LibGR3.triangulateindexed(data, isolevel, dim_x, dim_y, dim_z, stride_x, stride_y,
        stride_z, step_x, step_y, step_z, offset_x, offset_y, offset_z,
        num_vertices, vertices, normals, num_indices, indices)
    end
  end

  def createisosurfacemesh(data, isolevel, dim_x, dim_y, dim_z, stride_x, stride_y,
                           stride_z, step_x, step_y, step_z, offset_x, offset_y, offset_z)
    mesh_ptr = uninitialized Int32
    with_error_check do
      LibGR3.createisosurfacemesh(pointerof(mesh_ptr), data, isolevel, dim_x, dim_y, dim_z,
        stride_x, stride_y, stride_z, step_x, step_y, step_z,
        offset_x, offset_y, offset_z)
    end
    mesh_ptr
  end

  def isosurface(nx, ny, nz, data, isovalue, color, strides)
    unless nx == ny && ny == nz && nx >= 2
      raise ArgumentError.new("GR3.isosurface requires a cubic grid with at least two voxels per axis")
    end
    count = nx.to_i64 ** 3
    if strides && !strides.to_unsafe.null?
      axis_strides = strides.is_a?(Pointer) ? Slice.new(strides, 3) : strides
      ensure_buffer_size(axis_strides, 3, "strides")
      count = isosurface_stride_size(nx, count, axis_strides[0], axis_strides[1], axis_strides[2])
    end
    pixels = float_buffer(data, count, "data")
    rgb = color ? float_buffer(color, 3, "color") : Pointer(Float32).null
    strides_ptr = strides ? strides.to_unsafe : Pointer(Int32).null
    with_error_check { LibGR3.isosurface(nx, ny, nz, pixels, isovalue, rgb, strides_ptr) }
  end

  private def isosurface_stride_size(nx, capacity, sx, sy, sz)
    raise ArgumentError.new("strides must be positive") unless sx > 0 && sy > 0 && sz > 0
    count = (nx - 1) * (sx.to_i64 + sy + sz) + 1
    raise ArgumentError.new("strides exceed the volume size") if count > capacity
    count
  end

  def createxslicemesh(data, ix, dim_x, dim_y, dim_z, stride_x, stride_y, stride_z,
                       step_x, step_y, step_z, offset_x, offset_y, offset_z)
    mesh_ptr = uninitialized Int32
    with_error_check do
      LibGR3.createxslicemesh(pointerof(mesh_ptr), data, ix, dim_x, dim_y, dim_z, stride_x,
        stride_y, stride_z, step_x, step_y, step_z, offset_x, offset_y,
        offset_z)
    end
    mesh_ptr
  end

  def createyslicemesh(data, iy, dim_x, dim_y, dim_z, stride_x, stride_y, stride_z,
                       step_x, step_y, step_z, offset_x, offset_y, offset_z)
    mesh_ptr = uninitialized Int32
    with_error_check do
      LibGR3.createyslicemesh(pointerof(mesh_ptr), data, iy, dim_x, dim_y, dim_z, stride_x,
        stride_y, stride_z, step_x, step_y, step_z, offset_x, offset_y,
        offset_z)
    end
    mesh_ptr
  end

  def createzslicemesh(data, iz, dim_x, dim_y, dim_z, stride_x, stride_y, stride_z,
                       step_x, step_y, step_z, offset_x, offset_y, offset_z)
    mesh_ptr = uninitialized Int32
    with_error_check do
      LibGR3.createzslicemesh(pointerof(mesh_ptr), data, iz, dim_x, dim_y, dim_z, stride_x,
        stride_y, stride_z, step_x, step_y, step_z, offset_x, offset_y,
        offset_z)
    end
    mesh_ptr
  end

  def drawxslicemesh(data, ix, dim_x, dim_y, dim_z, stride_x, stride_y, stride_z,
                     step_x, step_y, step_z, offset_x, offset_y, offset_z)
    with_error_check do
      LibGR3.drawxslicemesh(data, ix, dim_x, dim_y, dim_z, stride_x, stride_y, stride_z,
        step_x, step_y, step_z, offset_x, offset_y, offset_z)
    end
  end

  def drawyslicemesh(data, iy, dim_x, dim_y, dim_z, stride_x, stride_y, stride_z,
                     step_x, step_y, step_z, offset_x, offset_y, offset_z)
    with_error_check do
      LibGR3.drawyslicemesh(data, iy, dim_x, dim_y, dim_z, stride_x, stride_y, stride_z,
        step_x, step_y, step_z, offset_x, offset_y, offset_z)
    end
  end

  def drawzslicemesh(data, iz, dim_x, dim_y, dim_z, stride_x, stride_y, stride_z,
                     step_x, step_y, step_z, offset_x, offset_y, offset_z)
    with_error_check do
      LibGR3.drawzslicemesh(data, iz, dim_x, dim_y, dim_z, stride_x, stride_y, stride_z,
        step_x, step_y, step_z, offset_x, offset_y, offset_z)
    end
  end

  def drawtubemesh(n, points, colors, radii, num_steps = 10, num_segments = 20)
    points = float_buffer(points, n * 3, "points")
    colors = float_buffer(colors, n * 3, "colors")
    radii = float_buffer(radii, n, "radii")
    with_error_check { LibGR3.drawtubemesh(n, points, colors, radii, num_steps, num_segments) }
  end

  def createtubemesh(n, points, colors, radii, num_steps = 10, num_segments = 20)
    points = float_buffer(points, n * 3, "points")
    colors = float_buffer(colors, n * 3, "colors")
    radii = float_buffer(radii, n, "radii")
    mesh_ptr = uninitialized Int32
    with_error_check { LibGR3.createtubemesh(pointerof(mesh_ptr), n, points, colors, radii, num_steps, num_segments) }
    mesh_ptr
  end

  def drawspins(n, positions, directions, colors, cone_radius, cylinder_radius,
                cone_height, cylinder_height)
    return if n == 0
    positions = float_buffer(positions, n * 3, "positions")
    directions = float_buffer(directions, n * 3, "directions")
    with_error_check do
      color_data = draw_color_buffer(colors, n)
      LibGR3.drawspins(n, positions, directions, color_data, cone_radius, cylinder_radius,
        cone_height, cylinder_height)
    end
  end

  def drawmolecule(n, positions, colors, radii, bond_radius, bond_color, bond_delta)
    return if n == 0
    positions = float_buffer(positions, n * 3, "positions")
    colors = float_buffer(colors, n * 3, "colors")
    radii = float_buffer(radii, n, "radii")
    bond_color = float_buffer(bond_color, 3, "bond color")
    with_error_check do
      # Native bond cylinders have three color components regardless of alpha mode.
      alpha = TRANSPARENCY_OPAQUE
      LibGR3.getalphamode(pointerof(alpha))
      LibGR3.setalphamode(TRANSPARENCY_OPAQUE)
      begin
        LibGR3.drawmolecule(n, positions, colors, radii, bond_radius, bond_color, bond_delta)
      ensure
        LibGR3.setalphamode(alpha)
      end
    end
  end

  def drawtrianglesurface(n, triangles)
    with_error_check { LibGR3.drawtrianglesurface(n, triangles) }
  end

  def volume(nx, ny, nz, data, algorithm, dmin_ptr, dmax_ptr)
    with_error_check { LibGR3.volume(nx, ny, nz, data, algorithm, dmin_ptr, dmax_ptr) }
  end

  def volume_2pass(nx, ny, nz, data, algorithm, dmin_ptr, dmax_ptr, context)
    with_error_check { LibGR3.volume_2pass(nx, ny, nz, data, algorithm, dmin_ptr, dmax_ptr, context) }
  end

  def getalphamode
    mode = 0
    getalphamode(pointerof(mode))
    mode
  end

  def getalphamode(mode)
    with_error_check { LibGR3.getalphamode(mode) }
  end

  def setalphamode(mode)
    with_error_check { LibGR3.setalphamode(mode) }
  end

  def setclipping(xmin, xmax, ymin, ymax, zmin, zmax)
    with_error_check { LibGR3.setclipping(xmin, xmax, ymin, ymax, zmin, zmax) }
  end

  def getclipping
    xmin = xmax = ymin = ymax = zmin = zmax = 0_f32
    getclipping(pointerof(xmin), pointerof(xmax), pointerof(ymin), pointerof(ymax), pointerof(zmin), pointerof(zmax))
    {xmin, xmax, ymin, ymax, zmin, zmax}
  end

  def getclipping(xmin, xmax, ymin, ymax, zmin, zmax)
    with_error_check { LibGR3.getclipping(xmin, xmax, ymin, ymax, zmin, zmax) }
  end

  private def heightmap_buffer(values : Array(Array(T)), width, height) forall T
    heightmap_buffer(grid_buffer(values, width, height, "heightmap"), width, height)
  end

  private def heightmap_buffer(values, width, height)
    raise ArgumentError.new("heightmaps need at least two points per axis") unless width >= 2 && height >= 2
    float_buffer(values, width * height, "heightmap")
  end

  private def draw_color_size(alpha_mode)
    case alpha_mode
    when TRANSPARENCY_TRANSMIT then 4
    when TRANSPARENCY_FILTER   then 6
    else                            3
    end
  end

  # Called while the native state lock is held so the alpha mode cannot change
  # between sizing the color buffer and submitting it.
  private def draw_color_buffer(colors, count)
    alpha_mode = TRANSPARENCY_OPAQUE
    LibGR3.getalphamode(pointerof(alpha_mode))
    float_buffer(colors, count * draw_color_size(alpha_mode), "colors")
  end

  private def surface_buffers(nx, ny, x, y, z : Array(Array(T))) forall T
    surface_buffers(nx, ny, x, y, grid_buffer(z, nx, ny, "z"))
  end

  private def surface_buffers(nx, ny, x, y, z)
    raise ArgumentError.new("surfaces need at least two points per axis") unless nx >= 2 && ny >= 2
    {float_buffer(x, nx, "x"), float_buffer(y, ny, "y"), float_buffer(z, nx * ny, "z")}
  end

  private def surface3d_buffers(nx, ny, x, y, z)
    raise ArgumentError.new("surfaces need at least two points per axis") unless nx >= 2 && ny >= 2
    count = nx * ny
    {float_buffer(x, count, "x"), float_buffer(y, count, "y"), float_buffer(z, count, "z")}
  end

  private def mesh_buffers(n, vertices, normals, colors)
    {float_buffer(vertices, n * 3, "vertices"), float_buffer(normals, n * 3, "normals"),
     float_buffer(colors, n * 3, "colors")}
  end

  private def mesh_indices(data : Int32*, count, vertex_count)
    data
  end

  private def mesh_indices(data, count, vertex_count)
    ensure_buffer_size(data, count, "indices")
    Array(Int32).new(count) do |i|
      index = data[i]
      raise ArgumentError.new("invalid mesh vertex index") unless 0 <= index < vertex_count
      index.to_i32
    end
  end

  private def float_buffer(data : Nil, count, name)
    raise ArgumentError.new("#{name} is required") unless count == 0
    Pointer(Float32).null
  end

  private def float_buffer(data : Float32*, count, name)
    data
  end

  private def float_buffer(data : Array(Array(T)), count, name) forall T
    float_buffer(data.flatten, count, name)
  end

  private def float_buffer(data, count, name)
    ensure_buffer_size(data, count, name)
    Pointer(Float32).malloc(count.to_i32) { |i| data[i].to_f32 }
  end

  private def error_message(error_code)
    begin
      ptr = LibGR3.geterrorstring(error_code)
      return String.new(ptr) unless ptr.null?
    rescue
    end

    if error_code >= 0 && error_code < ERROR_MESSAGES.size
      ERROR_MESSAGES[error_code]
    else
      "unknown error"
    end
  end
end
