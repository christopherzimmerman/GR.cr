require "./libgr"
require "./constants"
require "../gr_common/utils"

module GR
  include GRCommon::Utils

  # Draws a flat volume with x varying fastest, then y, then z. GR must
  # use an orthographic or perspective projection. The optional `lower`
  # and `upper` bounds are xyz vectors in world coordinates.
  #
  # Returns `{min, max}` for the colormap. A negative input limit asks
  # GR to compute that limit from the rendered data.
  def cpubasedvolume(nx, ny, nz, data, algorithm = VOLUME_MIP, *, min = -1.0, max = -1.0,
                     lower = nil, upper = nil)
    pixels = volume_buffer(nx, ny, nz, data)
    dmin, dmax = min.to_f64, max.to_f64
    LibGR.cpubasedvolume(nx, ny, nz, pixels, algorithm, pointerof(dmin), pointerof(dmax),
      volume_bound(lower), volume_bound(upper))
    {dmin, dmax}
  end

  # Computes a volume image and returns native state containing `dmin`
  # and `dmax`. Pass that state back to draw and release it. Set its
  # action to `TWO_PASS_CLEANUP` before the second call to release it
  # without drawing.
  def cpubasedvolume_2pass(nx, ny, nz, data, algorithm = VOLUME_MIP, context : LibGR::CpuBasedVolume2PassT*? = nil,
                           *, min = -1.0, max = -1.0, lower = nil, upper = nil)
    pixels = volume_buffer(nx, ny, nz, data)
    dmin, dmax = min.to_f64, max.to_f64
    if context
      dmin, dmax = context.value.dmin, context.value.dmax
    end
    result = LibGR.cpubasedvolume_2pass(nx, ny, nz, pixels, algorithm, pointerof(dmin), pointerof(dmax),
      volume_bound(lower), volume_bound(upper), context || Pointer(LibGR::CpuBasedVolume2PassT).null)
    result unless result.null?
  end

  # Renders scattered samples using a C-compatible interpolation kernel.
  def volume_nogrid(points, algorithm, kernel : LibGR::KernelF, radius, *, extra_data : Void* = Pointer(Void).null,
                    min = -1.0, max = -1.0, radius_callback : LibGR::RadiusF? = nil)
    raise ArgumentError.new("points must be non-empty") if points.empty?
    dmin, dmax = min.to_f64, max.to_f64
    LibGR.volume_nogrid(LibC::ULong.new(points.size), points, extra_data, algorithm, kernel,
      pointerof(dmin), pointerof(dmax), radius, radius_callback)
    {dmin, dmax}
  end

  def volume_interp_tri_linear_init(x_extent, y_extent, z_extent)
    LibGR.volume_interp_tri_linear_init(x_extent, y_extent, z_extent)
  end

  def volume_interp_gauss_init(determinant, matrix)
    LibGR.volume_interp_gauss_init(determinant, float64(grid_buffer(matrix, 3, 3, "matrix")))
  end

  def volume_interp_tri_linear : LibGR::KernelF
    ->LibGR.volume_interp_tri_linear(LibGR::DataPoint3dT*, Void*, LibGR::Point3dT*, LibGR::Point3dT*)
  end

  def volume_interp_gauss : LibGR::KernelF
    ->LibGR.volume_interp_gauss(LibGR::DataPoint3dT*, Void*, LibGR::Point3dT*, LibGR::Point3dT*)
  end

  private def volume_buffer(nx, ny, nz, data)
    raise ArgumentError.new("invalid volume dimensions") unless nx > 0 && ny > 0 && nz > 0
    ensure_buffer_size(data, nx.to_i64 * ny * nz, "data")
    float64(data)
  end

  private def volume_bound(bound)
    return Pointer(Float64).null unless bound
    ensure_buffer_size(bound, 3, "bound")
    float64(bound)
  end
end
