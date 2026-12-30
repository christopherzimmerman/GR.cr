require "./gr_common/config.cr"
require "./gr/constants"
require "./gr/libgr"
require "./gr/metadata"
require "./gr/volume"
require "./gr_common/utils"

# Draws with GR using the current GKS workstation.
#
# Use `beginprint` with a block for file output or `updatews` to submit
# drawing commands to the current workstation.
module GR
  include GRCommon::Utils
  extend self

  def debug
    LibGR.debug
  end

  def initgr
    LibGR.initgr
  end

  def opengks
    LibGR.opengks
  end

  def closegks
    LibGR.closegks
  end

  # Flushes drawing commands to the current workstation.
  def updatews
    LibGR.updatews
  end

  def clearws
    LibGR.clearws
  end

  def inqdspsize
    LibGR.inqdspsize(out mwidth, out mheight, out width, out height)
    {mwidth, mheight, width, height}
  end

  def openws(i0, c, i1)
    LibGR.openws(i0, to_cchar(c), i1)
  end

  def closews(i0)
    LibGR.closews(i0)
  end

  def activatews(i0)
    LibGR.activatews(i0)
  end

  def deactivatews(i0)
    LibGR.deactivatews(i0)
  end

  def configurews
    LibGR.configurews
  end

  # Draws a line through matching x and y coordinates in world coordinates.
  #
  # `linewidth` can be a single width or an array with one width per point.
  # `line_z` can be a packed RGB color or an array of scalars mapped through
  # the current colormap. Omitted attributes use the current line settings.
  def polyline(x, y, linewidth = nil, line_z = nil)
    n = ensure_same_length(x, y)
    return LibGR.polyline(n, float64(x), float64(y)) if linewidth.nil? && line_z.nil?

    sizes = gdp_sizes(linewidth || inqlinewidth, n)
    colors = gdp_colors(line_z || inqcolor(inqlinecolorind), n)
    gdp(x, y, GDP_DRAW_LINES, sizes.zip(colors).flat_map(&.to_a))
  end

  # Draws the current marker symbol at matching x and y coordinates.
  #
  # `markersize` can be a single scale factor or one per point. An array
  # passed as `marker_z` maps scalars through the current colormap. A scalar
  # `marker_z` is a packed RGB color.
  def polymarker(x, y, markersize = nil, marker_z = nil)
    n = ensure_same_length(x, y)
    return LibGR.polymarker(n, float64(x), float64(y)) if markersize.nil? && marker_z.nil?

    sizes = gdp_sizes(markersize || inqmarkersize, n)
    colors = gdp_colors(marker_z || inqcolor(inqmarkercolorind), n)
    gdp(x, y, GDP_DRAW_MARKERS, sizes.zip(colors).flat_map(&.to_a))
  end

  # Maps a collection of scalar values to packed RGB using the current colormap.
  def to_rgb_color(values)
    return [] of Int32 if values.empty?
    low, high = values.minmax
    return Array(Int32).new(values.size, 0) if low == high

    width = high.to_f64 - low.to_f64
    values.map do |value|
      fraction = (value.to_f64 - low.to_f64) / width
      inqcolor(1000 + (fraction * 255).round.to_i)
    end
  end

  private def gdp_sizes(values, count)
    if values.is_a?(Number)
      Array(Int32).new(count, (values * 100).round.to_i32)
    else
      raise ArgumentError.new("size mismatch") unless values.size == count
      values.map { |value| (value * 100).round.to_i32 }
    end
  end

  private def gdp_colors(values, count)
    if values.is_a?(Number)
      Array(Int32).new(count, values.to_i32)
    else
      raise ArgumentError.new("size mismatch") unless values.size == count
      to_rgb_color(values)
    end
  end

  def fillarea(x, y)
    n = ensure_same_length(x, y)
    LibGR.fillarea(n, float64(x), float64(y))
  end

  # Draws indexed colors in a `dimx` by `dimy` raster. Supply rows of
  # `dimx` color indices or a flat array with x varying fastest.
  def cellarray(xmin, xmax, ymin, ymax, dimx, dimy, color)
    LibGR.cellarray(xmin, xmax, ymin, ymax, dimx, dimy, 1, 1, dimx, dimy, int32(grid_buffer(color, dimx, dimy, "color")))
  end

  # Draws a raster with nonuniform cell spacing. Each coordinate array
  # can specify cell centers (one per cell) or edges (one more than the
  # number of cells).
  def nonuniformcellarray(x, y, dimx, dimy, color)
    if x.size < dimx || x.size > dimx + 1 || y.size < dimy || y.size > dimy + 1
      raise ArgumentError.new("size mismatch")
    end

    dx = (dimx == x.size ? -dimx : dimx)
    dy = (dimy == y.size ? -dimy : dimy)
    LibGR.nonuniformcellarray(float64(x), float64(y), dx, dy, 1, 1, dimx, dimy, int32(grid_buffer(color, dimx, dimy, "color")))
  end

  # Draws indexed colors in polar coordinates around `{x_org, y_org}`.
  # Angles are in degrees. Supply radial rows of `dimphi` colors or a
  # flat array with the angle varying fastest.
  def polarcellarray(x_org, y_org, phimin, phimax, rmin, rmax, dimphi, dimr, color)
    LibGR.polarcellarray(x_org, y_org, phimin, phimax, rmin, rmax, dimphi, dimr, 1, 1, dimphi, dimr, int32(grid_buffer(color, dimphi, dimr, "color")))
  end

  # Draws a polar raster with uneven spacing. Each coordinate array may
  # contain cell centers or edges. `phi` is in degrees.
  def nonuniformpolarcellarray(phi, r, dimphi, dimr, color, *, x_org = 0.0, y_org = 0.0)
    if phi.size < dimphi || phi.size > dimphi + 1 || r.size < dimr || r.size > dimr + 1
      raise ArgumentError.new("size mismatch")
    end

    dphi = (dimphi == phi.size ? -dimphi : dimphi)
    dr = (dimr == r.size ? -dimr : dimr)
    LibGR.nonuniformpolarcellarray(x_org, y_org, float64(phi), float64(r), dphi, dr, 1, 1, dimphi, dimr, int32(grid_buffer(color, dimphi, dimr, "color")))
  end

  def text(x, x1, c)
    LibGR.text(x, x1, to_cchar(c))
  end

  def textx(x, y, c, opts)
    LibGR.textx(x, y, to_cchar(c), opts)
  end

  private def text_bounds(size, &)
    tbx = Array.new(size, 0.0)
    tby = Array.new(size, 0.0)
    yield tbx, tby
    {tbx, tby}
  end

  def inqtext(x, y, c)
    text_bounds(4) { |tbx, tby| LibGR.inqtext(x, y, to_cchar(c), tbx, tby) }
  end

  def inqtextx(x, y, c, opts)
    text_bounds(4) { |tbx, tby| LibGR.inqtextx(x, y, to_cchar(c), opts, tbx, tby) }
  end

  # Draws a formula in normalized device coordinates. Use text precision
  # 3 with `DEFAULT_MATH_FONT` to select GR's bundled math renderer.
  def mathtex(x, x1, c)
    LibGR.mathtex(x, x1, to_cchar(c))
  end

  def textext(x, x1, c)
    LibGR.textext(x, x1, to_cchar(c))
  end

  def inqtextext(x, y, c)
    text_bounds(4) { |tbx, tby| LibGR.inqtextext(x, y, to_cchar(c), tbx, tby) }
  end

  # Draws a height field in the given `OPTION_*` mode. Provide sorted x and
  # y coordinates and either one z row per y coordinate or a flat z
  # array with x varying fastest.
  def surface(xa, xb, xc, i2)
    xc = grid_buffer(xc, xa.size, xb.size, "z")
    LibGR.surface(xa.size, xb.size, float64(xa), float64(xb), float64(xc), i2)
  end

  # Draws contour lines from sorted x and y coordinates, contour levels,
  # and z values in that order. The z grid is indexed by row (y), then
  # column (x), or flattened with x varying fastest.
  def contour(xa, xb, xc, xd, i4)
    xd = grid_buffer(xd, xa.size, xb.size, "z")
    LibGR.contour(xa.size, xb.size, xc.size, float64(xa), float64(xb),
      float64(xc), float64(xd), i4)
  end

  # Draws filled contour bands. The coordinate, level, and grid arguments
  # follow the same order as in `contour`.
  def contourf(xa, xb, xc, xd, i4)
    xd = grid_buffer(xd, xa.size, xb.size, "z")
    LibGR.contourf(xa.size, xb.size, xc.size, float64(xa), float64(xb),
      float64(xc), float64(xd), i4)
  end

  def polyline3d(xa, xb, xc)
    n = ensure_same_length(xa, xb, xc)
    LibGR.polyline3d(n, float64(xa), float64(xb), float64(xc))
  end

  def polymarker3d(xa, xb, xc)
    n = ensure_same_length(xa, xb, xc)
    LibGR.polymarker3d(n, float64(xa), float64(xb), float64(xc))
  end

  def axes3d(x, x1, x2, x3, x4, x5, i, i1, i2, x6)
    LibGR.axes3d(x, x1, x2, x3, x4, x5, i, i1, i2, x6)
  end

  def titles3d(c, c0, c1)
    LibGR.titles3d(to_cchar(c), to_cchar(c0), to_cchar(c1))
  end

  def verrorbars(xa, xb, xc, xd)
    n = ensure_same_length(xa, xb, xc, xd)
    LibGR.verrorbars(n, float64(xa), float64(xb), float64(xc), float64(xd))
  end

  def herrorbars(xa, xb, xc, xd)
    n = ensure_same_length(xa, xb, xc, xd)
    LibGR.herrorbars(n, float64(xa), float64(xb), float64(xc), float64(xd))
  end

  def hexbin(x, y, nbins)
    n = ensure_same_length(x, y)
    LibGR.hexbin(n, float64(x), float64(y), nbins)
  end

  # Computes bin counts and returns native state with the largest count in
  # `context.value.cntmax`. Returns `nil` if GR cannot bin the data.
  #
  # Pass the state to a second call with the same coordinates and bin count
  # to draw and release it. Set `context.value.action` to `TWO_PASS_CLEANUP`
  # before the second call to release the state without drawing.
  def hexbin_2pass(x, y, nbins, context : LibGR::Hexbin2PassT*? = nil)
    n = ensure_same_length(x, y)
    result = LibGR.hexbin_2pass(n, float64(x), float64(y), nbins, context || Pointer(LibGR::Hexbin2PassT).null)
    result unless result.null?
  end

  def gdp(x, y, primid, datrec)
    n = ensure_same_length(x, y)
    LibGR.gdp(n, float64(x), float64(y), primid, datrec.size, int32(datrec))
  end

  def spline(x, y, i1, i2)
    n = ensure_same_length(x, y)
    LibGR.spline(n, float64(x), float64(y), i1, i2)
  end

  def gridit(xd, yd, zd, nx, ny)
    n = ensure_same_length(xd, yd, zd)
    x_ptr = Pointer(Float64).malloc(nx)
    y_ptr = Pointer(Float64).malloc(ny)
    z_ptr = Pointer(Float64).malloc(nx * ny)
    LibGR.gridit(n, float64(xd), float64(yd), float64(zd), nx, ny, x_ptr, y_ptr, z_ptr)
    x = Array(Float64).new(nx) { |i| x_ptr[i] }
    y = Array(Float64).new(ny) { |i| y_ptr[i] }
    z = Array(Float64).new(nx * ny) { |i| z_ptr[i] }
    {x, y, z}
  end

  # Draws a path using GR path commands such as `M`, `L`, and `C`. Line
  # and Bézier commands consume the corresponding number of x/y pairs.
  def path(x, y, codes)
    n = ensure_same_length(x, y)
    LibGR.path(n, float64(x), float64(y), to_cchar(codes))
  end

  def setlinetype(type)
    LibGR.setlinetype(type)
  end

  def inqlinetype
    LibGR.inqlinetype(out type)
    type
  end

  def setlinewidth(width)
    LibGR.setlinewidth(width)
  end

  def inqlinewidth
    LibGR.inqlinewidth(out width)
    width
  end

  def setlinecolorind(color)
    LibGR.setlinecolorind(color)
  end

  def inqlinecolorind
    LibGR.inqlinecolorind(out color)
    color
  end

  def setmarkertype(type)
    LibGR.setmarkertype(type)
  end

  def inqmarkertype
    LibGR.inqmarkertype(out type)
    type
  end

  def setmarkersize(size)
    LibGR.setmarkersize(size)
  end

  def inqmarkersize
    LibGR.inqmarkersize(out size)
    size
  end

  def setmarkercolorind(color)
    LibGR.setmarkercolorind(color)
  end

  def inqmarkercolorind
    LibGR.inqmarkercolorind(out color)
    color
  end

  def settextfontprec(font, precision)
    LibGR.settextfontprec(font, precision)
  end

  def setcharexpan(factor)
    LibGR.setcharexpan(factor)
  end

  def setcharspace(spacing)
    LibGR.setcharspace(spacing)
  end

  def settextcolorind(color)
    LibGR.settextcolorind(color)
  end

  def inqtextcolorind
    LibGR.inqtextcolorind(out color)
    color
  end

  def setcharheight(height)
    LibGR.setcharheight(height)
  end

  def setwscharheight(chh, height)
    LibGR.setwscharheight(chh, height)
  end

  def inqcharheight
    LibGR.inqcharheight(out height)
    height
  end

  def setcharup(ux, uy)
    LibGR.setcharup(ux, uy)
  end

  def settextpath(path)
    LibGR.settextpath(path)
  end

  def settextalign(horizontal, vertical)
    LibGR.settextalign(horizontal, vertical)
  end

  def setfillintstyle(style)
    LibGR.setfillintstyle(style)
  end

  def inqfillintstyle
    LibGR.inqfillintstyle(out style)
    style
  end

  def setfillstyle(index)
    LibGR.setfillstyle(index)
  end

  def inqfillstyle
    LibGR.inqfillstyle(out index)
    index
  end

  def setfillcolorind(color)
    LibGR.setfillcolorind(color)
  end

  def inqfillcolorind
    LibGR.inqfillcolorind(out color)
    color
  end

  def setnominalsize(size)
    LibGR.setnominalsize(size)
  end

  def inqnominalsize
    LibGR.inqnominalsize(out size)
    size
  end

  def setcolorrep(index, red, green, blue)
    LibGR.setcolorrep(index, red, green, blue)
  end

  # Sets the coordinate bounds of the drawing in world coordinates.
  def setwindow(xmin, xmax, ymin, ymax)
    LibGR.setwindow(xmin, xmax, ymin, ymax)
  end

  def inqwindow
    LibGR.inqwindow(out xmin, out xmax, out ymin, out ymax)
    {xmin, xmax, ymin, ymax}
  end

  # Sets where the world-coordinate window appears in normalized device
  # coordinates (NDC).
  def setviewport(xmin, xmax, ymin, ymax)
    LibGR.setviewport(xmin, xmax, ymin, ymax)
  end

  def inqviewport
    LibGR.inqviewport(out xmin, out xmax, out ymin, out ymax)
    {xmin, xmax, ymin, ymax}
  end

  def selntran(transform)
    LibGR.selntran(transform)
  end

  def setclip(indicator)
    LibGR.setclip(indicator)
  end

  def setwswindow(xmin, xmax, ymin, ymax)
    LibGR.setwswindow(xmin, xmax, ymin, ymax)
  end

  def setwsviewport(xmin, xmax, ymin, ymax)
    LibGR.setwsviewport(xmin, xmax, ymin, ymax)
  end

  def createseg(segment)
    LibGR.createseg(segment)
  end

  def copysegws(segment)
    LibGR.copysegws(segment)
  end

  def redrawsegws
    LibGR.redrawsegws
  end

  def setsegtran(segment, fx, fy, transx, transy, phi, scalex, scaley)
    LibGR.setsegtran(segment, fx, fy, transx, transy, phi, scalex, scaley)
  end

  def closeseg
    LibGR.closeseg
  end

  def samplelocator
    LibGR.samplelocator(out x, out y, out stat)
    {x, y, stat}
  end

  def emergencyclosegks
    LibGR.emergencyclosegks
  end

  def updategks
    LibGR.updategks
  end

  def setspace(zmin, zmax, rotation, tilt)
    LibGR.setspace(zmin, zmax, rotation, tilt)
  end

  def inqspace
    LibGR.inqspace(out zmin, out zmax, out rotation, out tilt)
    {zmin, zmax, rotation, tilt}
  end

  def setscale(options)
    LibGR.setscale(options)
  end

  def inqscale
    LibGR.inqscale(out options)
    options
  end

  def setscientificformat(format_option)
    LibGR.setscientificformat(format_option)
  end

  def axes(x_tick, y_tick, x_org, y_org, major_x, major_y, tick_size)
    LibGR.axes(x_tick, y_tick, x_org, y_org, major_x, major_y, tick_size)
  end

  # Computes an `"X"`, `"Y"`, or `"TIMESTAMP"` axis. Omitted limits use the
  # current window, and an omitted tick interval lets GR choose the spacing.
  # The axis pointer and its native ticks and labels are valid only inside
  # the block. Call `drawaxis` or `drawaxes` there.
  def axis(spec : String, *, min = Float64::NAN, max = Float64::NAN, tick = Float64::NAN,
           org = Float64::NAN, position = Float64::NAN, major_count = 1, tick_size = Float64::NAN,
           label_position = Float64::NAN, draw_axis_line : Bool = true, label_orientation = 0, &)
    lo, hi = axis_limits(spec, min.to_f64, max.to_f64)
    step = tick.to_f64
    unless step.nan? || (step.finite? && step > 0 && (hi - lo) / step < Int32::MAX - 1)
      raise ArgumentError.new("invalid tick interval")
    end

    axis = LibGR::AxisT.new(min: lo, max: hi, tick: step, org: org.to_f64,
      position: position.to_f64, major_count: major_count, tick_size: tick_size.to_f64,
      label_position: label_position.to_f64, draw_axis_line: draw_axis_line ? 1 : 0,
      label_orientation: label_orientation)
    LibGR.axis(spec, pointerof(axis))
    begin
      yield pointerof(axis)
    ensure
      LibGR.freeaxis(pointerof(axis))
    end
  end

  private def axis_limits(spec, lo, hi)
    raise ArgumentError.new("expected X, Y or TIMESTAMP") unless spec.in?("X", "Y", "TIMESTAMP")
    if lo.nan? || hi.nan?
      xmin, xmax, ymin, ymax = inqwindow
      lo = spec == "Y" ? ymin : xmin if lo.nan?
      hi = spec == "Y" ? ymax : xmax if hi.nan?
    end
    raise ArgumentError.new("invalid axis limits") unless lo.finite? && hi.finite? && lo < hi
    {lo, hi}
  end

  def axes2d(*args)
    axes(*args)
  end

  def axeslbl(x_tick, y_tick, x_org, y_org, major_x, major_y, tick_size, x_label = nil, y_label = nil)
    LibGR.axeslbl(x_tick, y_tick, x_org, y_org, major_x, major_y, tick_size, x_label, y_label)
  end

  def drawaxis(axis)
    LibGR.drawaxis(axis)
  end

  # Draws axes from the pointers yielded by `axis`. Combine the
  # `AXES_*` flags to add twin axes or a grid.
  def drawaxes(x_axis = nil, y_axis = nil, options = AXES_SIMPLE_AXES)
    LibGR.drawaxes(x_axis, y_axis, options)
  end

  def grid(x_tick, y_tick, x_org, y_org, major_x, major_y)
    LibGR.grid(x_tick, y_tick, x_org, y_org, major_x, major_y)
  end

  def grid3d(x_tick, y_tick, z_tick, x_org, y_org, z_org, major_x, major_y, major_z)
    LibGR.grid3d(x_tick, y_tick, z_tick, x_org, y_org, z_org, major_x, major_y, major_z)
  end

  def settitles3d(x_title, y_title, z_title)
    LibGR.settitles3d(to_cchar(x_title), to_cchar(y_title), to_cchar(z_title))
  end

  def tricontour(x, y, z, levels)
    npoints = ensure_same_length(x, y, z)
    LibGR.tricontour(npoints, float64(x), float64(y), float64(z), levels.size, float64(levels))
  end

  def setcolormap(index)
    LibGR.setcolormap(index)
  end

  def inqcolormap
    LibGR.inqcolormap(out index)
    index
  end

  # Sets a custom colormap from equal-length RGB component arrays.
  # Supply `x` for nonuniformly spaced color stops.
  def setcolormapfromrgb(r, g, b, x = nil)
    n = ensure_same_length(r, g, b)
    ensure_same_length(r, x) if x
    x_ptr = x.nil? ? Pointer(Float64).null : float64(x)
    LibGR.setcolormapfromrgb(n, float64(r), float64(g), float64(b), x_ptr)
  end

  def inqcolormapinds
    LibGR.inqcolormapinds(out start_index, out end_index)
    {start_index, end_index}
  end

  def colorbar
    LibGR.colorbar
  end

  def inqcolor(color)
    LibGR.inqcolor(color, out rgb)
    rgb
  end

  def inqcolorfromrgb(red, green, blue)
    LibGR.inqcolorfromrgb(red, green, blue)
  end

  # Returns {index, distance}. An index of -1 means the distance limit was exceeded.
  def inqnearestcolorfromrgb(red, green, blue, excluded_range_min = -1, excluded_range_max = -1, distance_max = Float64::NAN)
    index = LibGR.inqnearestcolorfromrgb(red, green, blue, excluded_range_min, excluded_range_max, distance_max, out distance)
    {index, distance}
  end

  def setcolorlimits(min, max)
    LibGR.setcolorlimits(min, max)
  end

  def inqcolorlimits
    LibGR.inqcolorlimits(out min, out max)
    {min, max}
  end

  def hsvtorgb(h, s, v)
    LibGR.hsvtorgb(h, s, v, out r, out g, out b)
    {r, g, b}
  end

  def tick(amin, amax)
    LibGR.tick(amin, amax)
  end

  def validaterange(amin, amax)
    LibGR.validaterange(amin, amax)
  end

  def adjustlimits(amin, amax)
    new_amin, new_amax = amin.to_f64, amax.to_f64
    LibGR.adjustlimits(pointerof(new_amin), pointerof(new_amax))
    {new_amin, new_amax}
  end

  def adjustrange(amin, amax)
    new_amin, new_amax = amin.to_f64, amax.to_f64
    LibGR.adjustrange(pointerof(new_amin), pointerof(new_amax))
    {new_amin, new_amax}
  end

  # Opens a file workstation. GR chooses the format from the extension.
  # Call `endprint` when drawing is complete.
  def beginprint(pathname)
    LibGR.beginprint(to_cchar(pathname))
  end

  # Draws to a file and closes its workstation when the block exits.
  #
  # ```
  # GR.beginprint("line.svg") do
  #   GR.polyline([0.0, 1.0], [0.0, 1.0])
  # end
  # ```
  def beginprint(pathname, &)
    beginprint(pathname)
    begin
      yield
    ensure
      endprint
    end
  end

  def beginprintext(pathname, mode, fmt, orientation)
    LibGR.beginprintext(to_cchar(pathname), to_cchar(mode), to_cchar(fmt), to_cchar(orientation))
  end

  def endprint
    LibGR.endprint
  end

  def ndctowc(x, y)
    new_x, new_y = x.to_f64, y.to_f64
    LibGR.ndctowc(pointerof(new_x), pointerof(new_y))
    {new_x, new_y}
  end

  def wctondc(x, y)
    new_x, new_y = x.to_f64, y.to_f64
    LibGR.wctondc(pointerof(new_x), pointerof(new_y))
    {new_x, new_y}
  end

  def wc3towc(x, y, z)
    new_x, new_y, new_z = x.to_f64, y.to_f64, z.to_f64
    LibGR.wc3towc(pointerof(new_x), pointerof(new_y), pointerof(new_z))
    {new_x, new_y, new_z}
  end

  def drawrect(xmin, xmax, ymin, ymax)
    LibGR.drawrect(xmin, xmax, ymin, ymax)
  end

  def fillrect(xmin, xmax, ymin, ymax)
    LibGR.fillrect(xmin, xmax, ymin, ymax)
  end

  def drawarc(xmin, xmax, ymin, ymax, a1, a2)
    LibGR.drawarc(xmin, xmax, ymin, ymax, a1, a2)
  end

  def fillarc(xmin, xmax, ymin, ymax, a1, a2)
    LibGR.fillarc(xmin, xmax, ymin, ymax, a1, a2)
  end

  # Draws a path from `{x, y}` pairs and numeric `PATH_*` codes. Use `nil`
  # for a polyline or set `fill` to 1 for a filled path.
  def drawpath(vertices, codes, fill)
    n = vertices.size
    return if n == 0
    codes = codes.to_slice if codes.is_a?(String)
    ensure_buffer_size(codes, n, "codes") if codes
    ptr = Pointer(LibGR::VertexT).malloc(n)
    vertices.each_with_index do |(x, y), i|
      ptr[i] = LibGR::VertexT.new(x: x.to_f64, y: y.to_f64)
    end
    LibGR.drawpath(n, ptr, codes ? uint8_ptr(codes) : Pointer(UInt8).null, fill)
  end

  def setarrowstyle(style)
    LibGR.setarrowstyle(style)
  end

  def setarrowsize(size)
    LibGR.setarrowsize(size)
  end

  def drawarrow(x1, y1, x2, y2)
    LibGR.drawarrow(x1, y1, x2, y2)
  end

  # Reads an image as `{width, height, pixels}`, with packed pixels in
  # row order. A failed read returns `{0, 0, [] of Int32}`.
  def readimage(path)
    status = LibGR.readimage(to_cchar(path), out width, out height, out pixels)
    return {0, 0, [] of Int32} if status != 0 || pixels.null?

    begin
      {width, height, Slice.new(pixels, width * height).to_a}
    ensure
      GRCommon::NativeMemory.free(pixels)
    end
  end

  # Draws packed pixels as a raster in world coordinates. With
  # `MODEL_RGB`, the packed format is `0xAABBGGRR`. Provide rows of
  # `width` pixels or a flat array with x varying fastest.
  def drawimage(xmin, xmax, ymin, ymax, width, height, data, model = 0)
    pixels = grid_buffer(data, width, height, "data").map(&.to_i32!)
    LibGR.drawimage(xmin, xmax, ymin, ymax, width, height, pixels, model)
  end

  def importgraphics(path)
    LibGR.importgraphics(to_cchar(path))
  end

  def setshadow(offsetx, offsety, blur)
    LibGR.setshadow(offsetx, offsety, blur)
  end

  def settransparency(alpha)
    LibGR.settransparency(alpha)
  end

  def inqtransparency
    LibGR.inqtransparency(out alpha)
    alpha
  end

  def setcoordxform(mat)
    LibGR.setcoordxform(float64(grid_buffer(mat, 2, 3, "matrix")))
  end

  def begingraphics(path)
    LibGR.begingraphics(to_cchar(path))
  end

  def endgraphics
    LibGR.endgraphics
  end

  def getgraphics
    ptr = LibGR.getgraphics
    ptr.null? ? "" : String.new(ptr)
  end

  def drawgraphics(data)
    LibGR.drawgraphics(to_cchar(data))
  end

  def startlistener
    LibGR.startlistener
  end

  def setcallback(callback)
    LibGR.setcallback(callback)
  end

  def inqgrplotport
    LibGR.inqgrplotport
  end

  def setgrplotport(port)
    LibGR.setgrplotport(port)
  end

  def inqmathtex(x, y, c)
    text_bounds(4) { |tbx, tby| LibGR.inqmathtex(x, y, to_cchar(c), tbx, tby) }
  end

  def mathtex3d(x, y, z, c, axis)
    LibGR.mathtex3d(x, y, z, to_cchar(c), axis)
  end

  def inqmathtex3d(x, y, z, c, axis)
    tbx = Array.new(4, 0.0)
    tby = Array.new(4, 0.0)
    tbz = Array.new(4, 0.0)
    tby2 = Array.new(4, 0.0)
    LibGR.inqmathtex3d(x, y, z, to_cchar(c), axis, tbx, tby, tbz, tby2)
    {tbx, tby, tbz, tby2}
  end

  def beginselection(index, type)
    LibGR.beginselection(index, type)
  end

  def endselection
    LibGR.endselection
  end

  def moveselection(x, y)
    LibGR.moveselection(x, y)
  end

  def resizeselection(type, x, y)
    LibGR.resizeselection(type, x, y)
  end

  def setbboxcallback(id, callback, hit_callback = nil)
    LibGR.setbboxcallback(id, callback, hit_callback)
  end

  def cancelbboxcallback
    LibGR.cancelbboxcallback
  end

  def beginpartial(id, callback)
    LibGR.beginpartial(id, callback)
  end

  def endpartial(id)
    LibGR.endpartial(id)
  end

  def inqbbox
    LibGR.inqbbox(out xmin, out xmax, out ymin, out ymax)
    {xmin, xmax, ymin, ymax}
  end

  def setbackground(xmin, xmax, ymin, ymax)
    LibGR.setbackground(xmin, xmax, ymin, ymax)
  end

  def clearbackground
    LibGR.clearbackground
  end

  def precision
    LibGR.precision
  end

  def text_maxsize
    LibGR.text_maxsize
  end

  def setregenflags(flags)
    LibGR.setregenflags(flags)
  end

  def inqregenflags
    LibGR.inqregenflags
  end

  def savestate
    LibGR.savestate
  end

  def restorestate
    LibGR.restorestate
  end

  def savecontext(context)
    LibGR.savecontext(context)
  end

  def selectcontext(context)
    LibGR.selectcontext(context)
  end

  def destroycontext(context)
    LibGR.destroycontext(context)
  end

  def unselectcontext
    LibGR.unselectcontext
  end

  def uselinespec(linespec)
    LibGR.uselinespec(to_cchar(linespec))
  end

  # Returns the number of triangles and an array of zero-based vertex
  # indices. Each consecutive triple describes one triangle.
  def delaunay(x, y)
    n = ensure_same_length(x, y)
    return {0, [] of Int32} if n < 3

    LibGR.delaunay(n, float64(x), float64(y), out count, out triangles)
    return {0, [] of Int32} if triangles.null?

    begin
      {count, Slice.new(triangles, count * 3).to_a}
    ensure
      GRCommon::NativeMemory.free(triangles)
    end
  end

  def reducepoints(x, y, n_out)
    n = ensure_same_length(x, y)
    raise ArgumentError.new("n_out must be non-negative") if n_out < 0
    return {x.map(&.to_f64), y.map(&.to_f64)} if n_out >= n

    x_out = Array(Float64).new(n_out, 0.0)
    y_out = Array(Float64).new(n_out, 0.0)
    paired = n_out - n_out % 2
    LibGR.reducepoints(n, float64(x), float64(y), paired, x_out, y_out) if paired > 0
    if n_out.odd?
      x_out[-1] = x[n - 1].to_f64
      y_out[-1] = y[n - 1].to_f64
    end
    {x_out, y_out}
  end

  # Returns indices of the input points along the boundary.
  def findboundary(x, y, radius = 0.0, radius_callback = nil)
    n = ensure_same_length(x, y)
    return [] of Int32 if n < 2

    contour = Slice(Int32).new(n * 2)
    count = LibGR.findboundary(n, float64(x), float64(y), radius, radius_callback, contour.size, contour)
    contour[0, count].to_a
  end

  def trisurface(x, y, z)
    n = ensure_same_length(x, y, z)
    LibGR.trisurface(n, float64(x), float64(y), float64(z))
  end

  # Returns the x and y derivatives on a regularly spaced grid. Each
  # output is flat with x varying fastest.
  def gradient(x, y, z, nx = x.size, ny = y.size)
    ensure_buffer_size(x, nx, "x")
    ensure_buffer_size(y, ny, "y")
    z = grid_buffer(z, nx, ny, "z")
    u = Pointer(Float64).malloc(nx * ny)
    v = Pointer(Float64).malloc(nx * ny)
    LibGR.gradient(nx, ny, float64(x), float64(y), float64(z), u, v)
    {
      Array(Float64).new(nx * ny) { |i| u[i] },
      Array(Float64).new(nx * ny) { |i| v[i] },
    }
  end

  def quiver(x, y, u, v, color)
    LibGR.quiver(x.size, y.size, float64(x), float64(y),
      float64(grid_buffer(u, x.size, y.size, "u")), float64(grid_buffer(v, x.size, y.size, "v")), color)
  end

  # Interpolates a z grid onto the Cartesian product of `xq` and `yq`.
  # Choose an `INTERP2_*` method and a value for samples outside the grid.
  # The result is flat with x varying fastest.
  def interp2(x, y, z, xq, yq, method, extrapval)
    z = grid_buffer(z, x.size, y.size, "z")
    zq = Pointer(Float64).malloc(xq.size * yq.size)
    LibGR.interp2(x.size, y.size, float64(x), float64(y), float64(z), xq.size, yq.size,
      float64(xq), float64(yq), zq, method, extrapval)
    Array(Float64).new(xq.size * yq.size) { |i| zq[i] }
  end

  # Returns a flat raster of point or line densities after applying `xform`.
  # `roi` is `{xmin, xmax, ymin, ymax}` in world coordinates.
  # `dims` is `{width, height}`, with x varying fastest in the result.
  def shade(x, y, *, lines : Bool = false, xform = XFORM_LINEAR, roi = inqwindow, dims = {1200, 1200})
    width, height = dims
    raise ArgumentError.new("invalid raster dimensions") unless width > 0 && height > 0

    bins = Array(Int32).new(width * height, 0)
    shade(x, y, lines ? 1 : 0, xform, roi, width, height, bins)
    bins
  end

  def shade(x, y, lines, xform, roi, width, height, bins)
    n = ensure_same_length(x, y)
    ensure_buffer_size(roi, 4, "roi")
    ensure_buffer_size(bins, width.to_i64 * height, "bins") unless bins.is_a?(Pointer)
    LibGR.shade(n, float64(x), float64(y), lines, xform, float64(roi), width, height, bins)
  end

  def shadepoints(x, y, xform, w, h)
    n = ensure_same_length(x, y)
    LibGR.shadepoints(n, float64(x), float64(y), xform, w, h)
  end

  # Draws a raster of point densities in the current window.
  # `dims` gives the raster width and height, and `xform` selects the
  # density-to-color transformation.
  def shadepoints(x, y, *, dims = {1200, 1200}, xform = XFORM_LINEAR)
    shadepoints(x, y, xform, dims[0], dims[1])
  end

  # Draws a raster of line densities. Use a NaN coordinate to separate
  # disconnected lines.
  def shadelines(x, y, *, dims = {1200, 1200}, xform = XFORM_LINEAR)
    shadelines(x, y, xform, dims[0], dims[1])
  end

  def shadelines(x, y, xform, w, h)
    n = ensure_same_length(x, y)
    LibGR.shadelines(n, float64(x), float64(y), xform, w, h)
  end

  def panzoom(x, y, zoom, angle = zoom)
    LibGR.panzoom(x, y, zoom, angle, out xmin, out xmax, out ymin, out ymax)
    {xmin, xmax, ymin, ymax}
  end

  def setresamplemethod(flag)
    LibGR.setresamplemethod(flag)
  end

  def inqresamplemethod
    LibGR.inqresamplemethod(out flag)
    flag
  end

  def setborderwidth(width)
    LibGR.setborderwidth(width)
  end

  def inqborderwidth
    LibGR.inqborderwidth(out width)
    width
  end

  def setbordercolorind(color)
    LibGR.setbordercolorind(color)
  end

  def inqbordercolorind
    LibGR.inqbordercolorind(out color)
    color
  end

  def selectclipxform(transform)
    LibGR.selectclipxform(transform)
  end

  def inqclipxform
    LibGR.inqclipxform(out transform)
    transform
  end

  def inqclip
    rectangle = Array.new(4, 0.0)
    LibGR.inqclip(out indicator, rectangle)
    {indicator, rectangle}
  end

  def setprojectiontype(type)
    LibGR.setprojectiontype(type)
  end

  def inqprojectiontype
    LibGR.inqprojectiontype(out type)
    type
  end

  def setperspectiveprojection(near_plane, far_plane, fov)
    LibGR.setperspectiveprojection(near_plane, far_plane, fov)
  end

  def inqperspectiveprojection
    LibGR.inqperspectiveprojection(out near_plane, out far_plane, out fov)
    {near_plane, far_plane, fov}
  end

  def settransformationparameters(a0, a1, a2, a3, a4, a5, a6, a7, a8)
    LibGR.settransformationparameters(a0, a1, a2, a3, a4, a5, a6, a7, a8)
  end

  def inqtransformationparameters
    LibGR.inqtransformationparameters(out camera_x, out camera_y, out camera_z,
      out up_x, out up_y, out up_z, out focus_x, out focus_y, out focus_z)
    {camera_x, camera_y, camera_z, up_x, up_y, up_z, focus_x, focus_y, focus_z}
  end

  def setorthographicprojection(left, right, bottom, top, near_plane, far_plane)
    LibGR.setorthographicprojection(left, right, bottom, top, near_plane, far_plane)
  end

  def inqorthographicprojection
    LibGR.inqorthographicprojection(out left, out right, out bottom, out top, out near_plane, out far_plane)
    {left, right, bottom, top, near_plane, far_plane}
  end

  def camerainteraction(rotate_x, rotate_y, rotate_z, zoom)
    LibGR.camerainteraction(rotate_x, rotate_y, rotate_z, zoom)
  end

  def setwindow3d(xmin, xmax, ymin, ymax, zmin, zmax)
    LibGR.setwindow3d(xmin, xmax, ymin, ymax, zmin, zmax)
  end

  def inqwindow3d
    LibGR.inqwindow3d(out xmin, out xmax, out ymin, out ymax, out zmin, out zmax)
    {xmin, xmax, ymin, ymax, zmin, zmax}
  end

  def setscalefactors3d(x_axis_scale, y_axis_scale, z_axis_scale)
    LibGR.setscalefactors3d(x_axis_scale, y_axis_scale, z_axis_scale)
  end

  def inqscalefactors3d
    LibGR.inqscalefactors3d(out x_axis_scale, out y_axis_scale, out z_axis_scale)
    {x_axis_scale, y_axis_scale, z_axis_scale}
  end

  def setspace3d(phi, theta, fov, camera_distance)
    LibGR.setspace3d(phi, theta, fov, camera_distance)
  end

  def inqspace3d
    LibGR.inqspace3d(out rotation, out phi, out theta, out fov, out camera_distance)
    {rotation, phi, theta, fov, camera_distance}
  end

  def text3d(x, y, z, c, axis)
    LibGR.text3d(x, y, z, to_cchar(c), axis)
  end

  def inqtext3d(x, y, z, c, axis)
    text_bounds(16) { |tbx, tby| LibGR.inqtext3d(x, y, z, to_cchar(c), axis, tbx, tby) }
  end

  def settextencoding(encoding)
    LibGR.settextencoding(encoding)
  end

  def inqtextencoding
    LibGR.inqtextencoding(out encoding)
    encoding
  end

  def loadfont(filename)
    LibGR.loadfont(to_cchar(filename), out font_index)
    font_index
  end

  def setthreadnumber(num)
    LibGR.setthreadnumber(num)
  end

  def setpicturesizeforvolume(width, height)
    LibGR.setpicturesizeforvolume(width, height)
  end

  def setvolumebordercalculation(flag)
    LibGR.setvolumebordercalculation(flag)
  end

  def setapproximativecalculation(flag)
    LibGR.setapproximativecalculation(flag)
  end

  def inqvolumeflags
    LibGR.inqvolumeflags(out border, out max_threads, out width, out height, out approximation)
    {border, max_threads, width, height, approximation}
  end

  def inqvpsize
    LibGR.inqvpsize(out width, out height, out device_pixel_ratio)
    {width, height, device_pixel_ratio}
  end

  # Draws faces with one packed color per face. The `faces` array repeats
  # a vertex count followed by that many one-based vertex indices.
  def polygonmesh3d(x, y, z, faces, colors)
    npoints = ensure_same_length(x, y, z)
    offset = 0
    colors.size.times do
      count = faces[offset]? || raise ArgumentError.new("missing face")
      offset += 1
      raise ArgumentError.new("invalid face size") unless 3 <= count <= faces.size - offset
      count.times do
        raise ArgumentError.new("invalid vertex index") unless 1 <= faces[offset] <= npoints
        offset += 1
      end
    end
    raise ArgumentError.new("extra face data") unless offset == faces.size
    LibGR.polygonmesh3d(npoints, float64(x), float64(y), float64(z), colors.size, int32(faces), colors.map(&.to_i32!))
  end

  def setmathfont(font)
    LibGR.setmathfont(font)
  end

  def inqmathfont
    LibGR.inqmathfont(out font)
    font
  end

  def setclipregion(region)
    LibGR.setclipregion(region)
  end

  def inqclipregion
    LibGR.inqclipregion(out region)
    region
  end

  def setclipsector(start_angle, end_angle)
    LibGR.setclipsector(start_angle, end_angle)
  end

  def inqclipsector
    LibGR.inqclipsector(out start_angle, out end_angle)
    {start_angle, end_angle}
  end

  def settextoffset(xoff, yoff)
    LibGR.settextoffset(xoff, yoff)
  end

  def getformat(origin, min, max, tick_width, major)
    raise ArgumentError.new("tick_width must be positive") unless tick_width > 0
    LibGR.getformat(out reference, origin, min, max, tick_width, major)
    reference
  end

  def ftoa(value, reference : LibGR::FormatReferenceT? = nil)
    ref = reference || LibGR::FormatReferenceT.new
    raise ArgumentError.new("invalid decimal precision") unless 0 <= ref.decimal_digits <= 255
    buffer = uninitialized UInt8[512]
    ptr = reference ? pointerof(ref) : Pointer(LibGR::FormatReferenceT).null
    String.new(LibGR.ftoa(buffer.to_unsafe, value, ptr))
  end

  def version
    String.new(LibGR.version)
  end
end
